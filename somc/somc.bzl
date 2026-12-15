"""Sony (somc) kernel entry point for the other packages: //build:somc.bzl.

The manifest links this file to build/somc.bzl, so techpacks (modules/*) and
the device trees load it by a path that does not depend on where the vendor
kernel is checked out (msm-kernel in 6.6, soc-repo in 6.12). Each kernel
version has its own copy with its own package.

  KERNEL     package of the vendor kernel: KERNEL + ":<soc>_<platform>",
             KERNEL + ":all_headers", ...
  PLATFORMS  the platform table (somc/platforms.bzl)
  get_all_variants, get_all_la_variants
             CLO's target/variant lists (target_variants.bzl of the vendor
             kernel) plus a (<soc>, <platform>) pair per Sony platform, e.g.
             ("parrot", "columbia"). The techpacks define their modules for
             every pair, (t, v) -> <t>_<v>_<module> built against
             KERNEL + ":<t>_<v>", so they define the Sony ones too, with
             CLO's code for the SoC (target == "parrot").
  SOMC_VARIANTS
             only the Sony pairs, for the techpacks that call their define
             function per variant instead of looping over the lists above
  config_variant(variant)
             the CLO variant whose configuration (defconfig fragments of the
             techpacks) a variant uses: perf for the Sony platforms, else the
             variant itself
"""

load("//msm-kernel:somc/platforms.bzl", _PLATFORMS = "PLATFORMS")
load(
    "//msm-kernel:target_variants.bzl",
    _get_all_la_variants = "get_all_la_variants",
    _get_all_variants = "get_all_variants",
)

KERNEL = "//msm-kernel"

PLATFORMS = _PLATFORMS

SOMC_VARIANTS = [(cfg.soc, platform) for platform, cfg in _PLATFORMS.items()]

def get_all_variants():
    return _get_all_variants() + SOMC_VARIANTS

def get_all_la_variants():
    return _get_all_la_variants() + SOMC_VARIANTS

def config_variant(variant):
    return "perf" if variant in _PLATFORMS else variant
