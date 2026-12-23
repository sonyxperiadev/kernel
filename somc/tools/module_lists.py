#!/usr/bin/env python3
"""Kernel module load lists for the Android build system, see somc/modules.bzl.

  vendor_boot  first stage: the modules of the first stage lists plus all the
               modules they depend on ("depends=" modinfo of the .ko files)
  vendor_dlkm  the vendor modules that are not first stage
  system_dlkm  the GKI modules of the system_dlkm list

The lists contain module file names (e.g. "qcom_ice.ko") in modules.order
order; the ones not in modules.order (external modules) come last, in the
order they were given.
"""

import argparse
import fnmatch
import os
import re
import sys
import tarfile


def strip(paths):
    """Lines of the files, without comments and blank lines."""
    lines = []
    for path in paths:
        with open(path) as f:
            for line in f:
                line = re.sub(r"#.*", "", line).rstrip()
                if line:
                    lines.append(line)
    return lines


def kos(paths):
    """Base names of the .ko files among paths."""
    return [os.path.basename(p) for p in paths if p.endswith(".ko")]


def modules_order(archive):
    """Module names of the modules.order files in a modules staging archive."""
    names = []
    with tarfile.open(archive) as tar:
        for member in tar:
            if member.isfile() and fnmatch.fnmatch(member.name, "*/modules.order"):
                lines = tar.extractfile(member).read().decode().split()
                names += [os.path.basename(l) for l in lines]
    return names


def ordered(names, order):
    """names in the order of order; the ones not in it last, as given."""
    wanted, known = set(names), set(order)
    result = []
    for name in order:
        if name in wanted and name not in result:
            result.append(name)
    return result + [n for n in names if n not in known]


def depends(ko):
    """Module names of the "depends=" modinfo of a .ko file."""
    with open(ko, "rb") as f:
        for field in f.read().split(b"\0"):
            if field.startswith(b"depends="):
                return [d for d in field[len("depends="):].decode().split(",") if d]
    return []


def key(name):
    """Module key: "depends=" names may differ from file names in "_"/"-"."""
    return name.removesuffix(".ko").replace("-", "_")


def closure(names, paths):
    """names plus all the modules they depend on, depth first."""
    files = {key(os.path.basename(p)): p for p in paths if p.endswith(".ko")}
    done, result = set(), []

    def add(name):
        k = key(name)
        if k in done:
            return
        done.add(k)
        result.append(os.path.basename(files[k]) if k in files else name)
        for dep in depends(files[k]) if k in files else []:
            add(dep + ".ko")

    for name in names:
        add(name)
    return result


def vendor_boot(args):
    built = set(kos(args.modules))
    with open(args.builtin) as f:
        builtin = f.read().split()
    wanted = []
    for name in closure(strip(args.lists), args.modules):
        if name in built:
            wanted.append(name)
        elif not any(b.endswith("/" + name) for b in builtin):
            print("WARNING: first stage: {} is not built, skipped".format(name), file=sys.stderr)
    return ordered(wanted, modules_order(args.order))


def vendor_dlkm(args):
    with open(args.vendor_boot) as f:
        first_stage = set(f.read().split())
    wanted = [n for n in kos(args.modules) if n not in first_stage]
    return ordered(wanted, modules_order(args.order))


def system_dlkm(args):
    wanted = [os.path.basename(n) for n in strip(args.lists)]
    return ordered(wanted, modules_order(args.order))


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="list", required=True)

    p = sub.add_parser("vendor_boot", help="first stage modules")
    p.add_argument("--lists", nargs="+", required=True, help="first stage lists")
    p.add_argument("--modules", nargs="+", required=True, help="vendor and GKI module files")
    p.add_argument("--builtin", required=True, help="modules.builtin of the GKI")
    p.set_defaults(func=vendor_boot)

    p = sub.add_parser("vendor_dlkm", help="second stage vendor modules")
    p.add_argument("--modules", nargs="+", required=True, help="vendor module files")
    p.add_argument("--vendor-boot", required=True, help="vendor_boot.modules.load")
    p.set_defaults(func=vendor_dlkm)

    p = sub.add_parser("system_dlkm", help="GKI modules")
    p.add_argument("--lists", nargs="+", required=True, help="system_dlkm module lists")
    p.set_defaults(func=system_dlkm)

    for p in sub.choices.values():
        p.add_argument("--order", required=True, help="modules staging archive (modules.order)")
        p.add_argument("-o", "--output", required=True, help="output load list")

    args = parser.parse_args()
    names = args.func(args)
    with open(args.output, "w") as f:
        f.write("".join(n + "\n" for n in names))


if __name__ == "__main__":
    main()
