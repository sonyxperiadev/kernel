"""Kernel module lists for the Android build system.

The boot, vendor_boot, vendor_dlkm and system_dlkm images are made by the
Android build system from the modules in dist and these lists:

  vendor_boot.modules.load  first stage: the platform's first stage lists and
                            modules, plus all the modules they depend on
                            (recovery loads it too: there is no
                            modules.load.recovery)
  vendor_dlkm.modules.load  the other vendor modules
  system_dlkm.modules.load  GKI modules (define_gki_module_list(), in the
                            GKI dist, the same for all platforms)

Load lists are in modules.order order (GKI modules not in it last) and
contain module file names (e.g. "qcom_ice.ko"). Blocklisted modules stay in
them: init and modprobe apply the blocklists at runtime. They are made by
somc/tools/module_lists.py.
"""

_GKI_MODULES = "//common:kernel_aarch64_modules"
_GKI_SYSTEM_DLKM_MODULES = "//common:android/gki_system_dlkm_modules_arm64"
_GKI_MODULES_BUILTIN = "//common:kernel_aarch64/modules.builtin"

_TOOL = ":somc_module_lists"

def _define_tool():
    if not native.existing_rule(_TOOL[1:]):
        native.py_binary(
            name = _TOOL[1:],
            srcs = ["somc/tools/module_lists.py"],
            main = "somc/tools/module_lists.py",
        )

def define_module_lists(name, kernel_build, vendor_modules, first_stage_lists, ext_modules):
    """Defines the genrules of the load lists.

    Args:
      name: prefix of the genrules (<name>_vendor_boot_modules_load, ...)
      kernel_build: the platform kernel_build target name
      vendor_modules: labels of the in-tree vendor .ko files of kernel_build
      first_stage_lists: files with first stage module names (like CLO's
        modules.list.msm.<soc>)
      ext_modules: external (techpack) module targets built against
        kernel_build; their .ko files are vendor modules too

    Returns:
      labels of the genrules
    """
    _define_tool()

    modules_archive = name + "_modules_staging_archive"
    native.filegroup(
        name = modules_archive,
        srcs = [":" + kernel_build],
        output_group = "modules_staging_archive",
    )
    modules_archive = ":" + modules_archive

    vendor = vendor_modules + ext_modules
    vendor_boot = ":{}_vendor_boot_modules_load".format(name)

    native.genrule(
        name = vendor_boot[1:],
        srcs = first_stage_lists + vendor + [modules_archive, _GKI_MODULES, _GKI_MODULES_BUILTIN],
        outs = [name + "/vendor_boot.modules.load"],
        tools = [_TOOL],
        cmd = "$(location {tool}) vendor_boot --lists {lists} --modules {vendor} $(locations {gki}) --builtin $(location {builtin}) --order $(location {archive}) -o $@".format(
            tool = _TOOL,
            lists = _locations(first_stage_lists),
            vendor = _locations(vendor),
            gki = _GKI_MODULES,
            builtin = _GKI_MODULES_BUILTIN,
            archive = modules_archive,
        ),
    )

    native.genrule(
        name = name + "_vendor_dlkm_modules_load",
        srcs = vendor + [modules_archive, vendor_boot],
        outs = [name + "/vendor_dlkm.modules.load"],
        tools = [_TOOL],
        cmd = "$(location {tool}) vendor_dlkm --modules {vendor} --vendor-boot $(location {vendor_boot}) --order $(location {archive}) -o $@".format(
            tool = _TOOL,
            vendor = _locations(vendor),
            vendor_boot = vendor_boot,
            archive = modules_archive,
        ),
    )

    return [
        vendor_boot,
        ":{}_vendor_dlkm_modules_load".format(name),
    ]

def define_gki_module_list(name, gki):
    """Defines the genrule of system_dlkm.modules.load of a GKI.

    Args:
      name: prefix of the genrule (<name>_system_dlkm_modules_load)
      gki: the GKI kernel_build (//common:kernel_aarch64[_16k])

    Returns:
      label of the genrule
    """
    _define_tool()

    archive = gki + "_modules_staging_archive"
    native.genrule(
        name = name + "_system_dlkm_modules_load",
        srcs = [_GKI_SYSTEM_DLKM_MODULES, archive],
        outs = [name + "/system_dlkm.modules.load"],
        tools = [_TOOL],
        cmd = "$(location {tool}) system_dlkm --lists $(location {lists}) --order $(location {archive}) -o $@".format(
            tool = _TOOL,
            lists = _GKI_SYSTEM_DLKM_MODULES,
            archive = archive,
        ),
    )
    return ":{}_system_dlkm_modules_load".format(name)

def _locations(labels):
    return " ".join(["$(locations {})".format(l) for l in labels])
