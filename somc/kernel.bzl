"""Sony (somc) platform kernels.

Every page size of the platforms of platforms.bzl gets:
  //msm-kernel:somc_gki[_16k]_dist    installs the GKI of the page size
                                      (//common:kernel_aarch64[_16k]): Image,
                                      its modules, system_dlkm.modules.load;
                                      the same for all platforms

Every platform of platforms.bzl gets:
  //msm-kernel:<soc>_<platform>       kernel_build of the vendor modules, on
                                      top of the GKI of the platform's page
                                      size; named like CLO's
                                      <target>_<variant>, e.g. parrot_columbia
  //msm-kernel:<soc>_<platform>_dist  installs everything else the Android
                                      build needs: bazel run ... --
                                      --destdir=DIR

The device trees come from //devicetree:<platform>_dt. The boot, vendor_boot,
vendor_dlkm and system_dlkm images are made by the Android build system.

Called from define_top_level_rules() of somc/msm_kernel_extensions.bzl, in
the //msm-kernel package: file labels are relative to msm-kernel.
"""

load("@bazel_skylib//rules:write_file.bzl", "write_file")
load("@rules_pkg//pkg:install.bzl", "pkg_install")
load("@rules_pkg//pkg:mappings.bzl", "pkg_files", "strip_prefix")
load("//build/kernel/kleaf:kernel.bzl", "kernel_build")
load(":somc/modules.bzl", "define_gki_module_list", "define_module_lists")
load(":somc/platforms.bzl", "PLATFORMS")

# GKI by page size.
_GKI = {
    "4k": "//common:kernel_aarch64",
    "16k": "//common:kernel_aarch64_16k",
}

# Name of the GKI dist (<name>_dist) by page size.
_GKI_DIST = {
    "4k": "somc_gki",
    "16k": "somc_gki_16k",
}

def _ko_files_impl(ctx):
    files = [f for t in ctx.attr.srcs for f in t[DefaultInfo].files.to_list() if f.extension == "ko"]
    return [DefaultInfo(files = depset(files))]

# Only the .ko of the external modules: their other outputs (e.g.
# <kernel>_modules.check_no_remaining of synx and eva) may share a name.
_ko_files = rule(
    implementation = _ko_files_impl,
    attrs = {"srcs": attr.label_list()},
)

def define_somc_platforms():
    page_sizes = {}
    for platform, cfg in PLATFORMS.items():
        if cfg.page_size not in _GKI:
            fail("{}: page_size must be one of {}".format(platform, _GKI.keys()))
        page_sizes[cfg.page_size] = None
        _define_platform(platform, cfg)
    for page_size in page_sizes:
        _define_gki(page_size)

def _define_gki(page_size):
    name = _GKI_DIST[page_size]
    gki = _GKI[page_size]

    pkg_files(
        name = name + "_dist_files",
        srcs = [
            gki + "/Image",
            gki + "_modules",
            define_gki_module_list(name, gki),
        ],
        strip_prefix = strip_prefix.files_only(),
    )

    pkg_install(
        name = name + "_dist",
        srcs = [name + "_dist_files"],
        visibility = ["//visibility:public"],
    )

def _define_platform(platform, cfg):
    name = "{}_{}".format(cfg.soc, platform)
    gki = _GKI[cfg.page_size]

    kernel_build(
        name = name,
        build_config = "somc/build.config.somc",
        defconfig_fragments = cfg.defconfig_fragments,
        outs = [".config", "Module.symvers"],
        module_outs = cfg.modules,
        make_goals = ["modules"],
        page_size = cfg.page_size,
        base_kernel = gki,
        collect_unstripped_modules = True,
        # Modules without debug info; the unstripped ones are kept in
        # bazel-bin/msm-kernel/<name>/unstripped for symbolizing.
        strip_modules = True,
        visibility = ["//visibility:public"],
    )

    vendor_modules = [":{}/{}".format(name, m) for m in cfg.modules]
    ext_modules = [m.format(kernel = name) for m in cfg.ext_modules]

    module_lists = define_module_lists(
        name = name,
        kernel_build = name,
        vendor_modules = vendor_modules,
        first_stage_lists = cfg.first_stage_lists,
        ext_modules = ext_modules,
    )

    for param in ["page_size", "kernel_cmdline", "bootconfig"]:
        write_file(
            name = "{}_{}".format(name, param),
            out = "{}/{}".format(name, param),
            content = _lines(getattr(cfg, param)),
        )

    _ko_files(
        name = name + "_ext_modules",
        srcs = ext_modules,
    )

    pkg_files(
        name = name + "_dist_files",
        srcs = [
            "//devicetree:{}_dt".format(platform),
            ":{}_page_size".format(name),
            ":{}_kernel_cmdline".format(name),
            ":{}_bootconfig".format(name),
        ] + vendor_modules + [name + "_ext_modules"] + module_lists,
        strip_prefix = strip_prefix.files_only(),
    )

    pkg_files(
        name = name + "_dist_blocklists",
        srcs = [cfg.vendor_dlkm_blocklist, cfg.system_dlkm_blocklist],
        renames = {
            cfg.vendor_dlkm_blocklist: "vendor_dlkm.modules.blocklist",
            cfg.system_dlkm_blocklist: "system_dlkm.modules.blocklist",
        },
    )

    pkg_install(
        name = name + "_dist",
        srcs = [name + "_dist_files", name + "_dist_blocklists"],
        visibility = ["//visibility:public"],
    )

def _lines(value):
    return ([value] if type(value) == "string" else value) + [""]
