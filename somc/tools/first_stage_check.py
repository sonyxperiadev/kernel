#!/usr/bin/env python3
"""Find the kernel modules a set of devices needs that are not first stage.

Follows the device tree from root nodes to their suppliers (regulators,
clocks, pinctrl, GPIOs, interconnects, IOMMUs, PHYs, extcon, power domains,
resets, mailboxes, ... and the parents of every node), maps the compatibles
on the way to modules by their "of:" aliases and prints the modules that are
not in the first stage load list.

Use it after changing the first stage lists (the Sony part of
modules.list.msm.<soc>) or the device trees, with the installed kernel
(build-kernels-kleaf.py):

  CK=$ANDROID_ROOT/kernel/sony/msm-6.6/common-kernel/columbia
  first_stage_check.py --dtb $CK/dtb/parrot-gen1.dtb --dtbo <device>.dtbo \\
      --modules $CK/vendor_ramdisk $CK/vendor_dlkm $CK/../gki/system_dlkm \\
      --first-stage $CK/vendor_ramdisk/modules.load --recovery

<device>.dtbo is the merged device overlay
(bazel-bin/devicetree/out/<platform>/<device>.dtbo). Roots are node paths or
compatibles; --recovery adds the devices recovery needs (display, USB, keys,
storage). Only device tree suppliers are found: modules needed otherwise (e.g.
ucsi_qti_glink, which gives the USB role) must be added by hand.

Needs pylibfdt (python3-libfdt) and, with --dtbo, ufdt_apply_overlay
(prebuilts/kernel-build-tools).
"""

import argparse
import glob
import os
import re
import subprocess
import sys
import tempfile

import libfdt

RECOVERY_ROOTS = [
    "qcom,sde-kms",         # display
    "qcom,dsi-display",
    "somc,dsi-display",     # Sony primary display
    "qcom,dwc-usb3-msm",    # USB
    "gpio-keys",            # volume keys
    "qcom,pm8998-pon",      # power key, volume down
    "qcom,ufshc",           # storage
]

# Phandle list properties: provider cells property for the arguments.
LISTS = {
    "clocks": "#clock-cells",
    "gpios": "#gpio-cells",
    "interconnects": "#interconnect-cells",
    "iommus": "#iommu-cells",
    "power-domains": "#power-domain-cells",
    "resets": "#reset-cells",
    "mboxes": "#mbox-cells",
    "interrupts-extended": "#interrupt-cells",
    "phys": "#phy-cells",
    "io-channels": "#io-channel-cells",
    "thermal-sensors": "#thermal-sensor-cells",
    "dmas": "#dma-cells",
    "nvmem-cells": None,
}

# Plain phandle (list) properties.
PHANDLES = {
    "extcon", "usb-phy", "interrupt-parent", "memory-region", "panel",
    "qcom,dsi-default-panel", "qcom,panel-supply-entries", "qcom,dsi-ctrl",
    "qcom,dsi-phy", "qcom,sde-rsc",
}


class Tree:
    def __init__(self, fdt):
        self.f = fdt

    def prop(self, o, name):
        try:
            return bytes(self.f.getprop(o, name))
        except libfdt.FdtException:
            return None

    def compatibles(self, o):
        v = self.prop(o, "compatible")
        return [c.decode() for c in v.rstrip(b"\0").split(b"\0")] if v else []

    def enabled(self, o):
        v = self.prop(o, "status")
        return v is None or v.rstrip(b"\0") in (b"okay", b"ok")

    def by_phandle(self, ph):
        try:
            return self.f.node_offset_by_phandle(ph)
        except libfdt.FdtException:
            return None

    def cells(self, o, name):
        v = self.prop(o, name)
        return int.from_bytes(v[:4], "big") if v else 0

    def path(self, o):
        return self.f.get_path(o)

    def parent(self, o):
        return self.f.parent_offset(o)

    def children(self, o):
        c = self.f.first_subnode(o, [libfdt.NOTFOUND])
        while c >= 0:
            yield c
            c = self.f.next_subnode(c, [libfdt.NOTFOUND])

    def all_nodes(self):
        stack = [0]
        while stack:
            o = stack.pop()
            yield o
            stack.extend(self.children(o))

    def references(self, o):
        """Supplier nodes referenced by the properties of node o."""
        out = []
        p = self.f.first_property_offset(o, [libfdt.NOTFOUND])
        while p >= 0:
            prop = self.f.get_property_by_offset(p)
            p = self.f.next_property_offset(p, [libfdt.NOTFOUND])
            name, value = prop.name, bytes(prop)
            words = [int.from_bytes(value[k:k + 4], "big") for k in range(0, len(value) - len(value) % 4, 4)]
            gpio = name in ("gpio",) or name.endswith("-gpios") or name.endswith("-gpio")
            key = name if name in LISTS else ("gpios" if gpio else None)
            if key:
                k = 0
                while k < len(words):
                    t = self.by_phandle(words[k])
                    if t is None:
                        k += 1
                        continue
                    out.append(t)
                    k += 1 + (self.cells(t, LISTS[key]) if LISTS[key] else 0)
            elif name.endswith("-supply") or name.startswith("pinctrl-") or name in PHANDLES:
                out.extend(t for t in map(self.by_phandle, words) if t is not None)
        return out


def module_aliases(dirs):
    """compatible -> module file names, from the "alias=of:" modinfo."""
    aliases = {}
    for d in dirs:
        for ko in glob.glob(os.path.join(d, "*.ko")):
            with open(ko, "rb") as f:
                for entry in f.read().split(b"\0"):
                    m = re.match(rb"alias=of:N\*T\*C(.+)$", entry)
                    if m:
                        compatible = re.sub(r"C\*$", "", m.group(1).decode()).rstrip("*")
                        aliases.setdefault(compatible, set()).add(os.path.basename(ko))
    return aliases


def find_modules(tree, aliases, roots):
    """module -> (node path, compatible, referenced from) for all suppliers."""
    found = {}
    seen = set()

    def visit(o, why):
        if o in seen:
            return
        seen.add(o)
        # The node, or for e.g. a regulator or pinctrl state, the nearest
        # ancestor with a compatible, and the parents (buses, PMICs).
        driver = o
        while driver and not tree.compatibles(driver):
            driver = tree.parent(driver)
        n = driver
        while n:
            for c in tree.compatibles(n):
                for m in aliases.get(c, ()):
                    found.setdefault(m, (tree.path(n), c, why))
            n = tree.parent(n)
        for node in {o, driver}:
            for ref in tree.references(node):
                visit(ref, tree.path(node))

    nodes = list(tree.all_nodes())
    for root in roots:
        hits = [o for o in nodes if (tree.path(o) == root or root in tree.compatibles(o)) and tree.enabled(o)]
        if not hits:
            print(f"warning: no enabled node for {root}", file=sys.stderr)
        for o in hits:
            visit(o, "root " + root)
            for c in tree.children(o):
                if tree.enabled(c):
                    visit(c, "root " + root)
    return found


def load_tree(dtb, dtbo, ufdt):
    if not dtbo:
        return open(dtb, "rb").read()
    with tempfile.TemporaryDirectory() as tmp:
        out = os.path.join(tmp, "final.dtb")
        subprocess.run([ufdt, dtb, dtbo, out], check=True, stdout=subprocess.DEVNULL)
        return open(out, "rb").read()


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    default_ufdt = os.path.normpath(os.path.join(
        here, "../../../prebuilts/kernel-build-tools/linux-x86/bin/ufdt_apply_overlay"))
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--dtb", required=True, help="SoC dtb (or the final dtb without --dtbo)")
    parser.add_argument("--dtbo", help="device overlay, applied to --dtb")
    parser.add_argument("--modules", nargs="+", required=True, help="directories with all the .ko files")
    parser.add_argument("--first-stage", required=True, help="first stage modules.load")
    parser.add_argument("--recovery", action="store_true", help="add the roots recovery needs")
    parser.add_argument("--all", action="store_true", help="also print the modules already first stage")
    parser.add_argument("--ufdt", default=default_ufdt, help="ufdt_apply_overlay")
    parser.add_argument("roots", nargs="*", help="node paths or compatibles")
    args = parser.parse_args()

    roots = args.roots + (RECOVERY_ROOTS if args.recovery else [])
    if not roots:
        parser.error("no roots (give node paths/compatibles or --recovery)")

    tree = Tree(libfdt.Fdt(load_tree(args.dtb, args.dtbo, args.ufdt)))
    first = {l.strip() for l in open(args.first_stage) if l.strip()}
    found = find_modules(tree, module_aliases(args.modules), roots)

    missing = 0
    for module, (path, compatible, why) in sorted(found.items()):
        in_first = module in first
        if in_first and not args.all:
            continue
        missing += not in_first
        mark = " " if in_first else "!"
        print(f"{mark} {module:32} {compatible:40} {path}  <- {why}")
    print(f"{missing} module(s) not first stage", file=sys.stderr)
    return 1 if missing else 0


if __name__ == "__main__":
    sys.exit(main())
