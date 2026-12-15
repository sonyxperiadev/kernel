"""Sony (somc) msm_kernel_extensions.bzl.

//build:msm_kernel_extensions.bzl links here (see the kernel_platform local
manifest). It is CLO's extension point for the msm-kernel Bazel targets and
replaces CLO's default (//msm-kernel:msm_kernel_extensions.bzl), with the
same hooks, except:
  - define_top_level_rules() also defines the Sony platform kernels
    (kernel.bzl) and exports the kernel's dt-bindings headers for the device
    trees (//msm-kernel:somc_dt_bindings)
  - the CLO targets build no device trees: get_dtb_list(), get_dtbo_list()
    and get_dtstree() are empty. Device trees are built in //devicetree.
No CLO .bzl file has to be changed. Loads use absolute labels because this
file is loaded as //build:msm_kernel_extensions.bzl.
"""

load("@bazel_skylib//rules:common_settings.bzl", "bool_flag")
load("//msm-kernel:somc/kernel.bzl", "define_somc_platforms")

def define_top_level_rules():
    native.filegroup(
        name = "somc_dt_bindings",
        srcs = native.glob(["include/dt-bindings/**"]),
        visibility = ["//devicetree:__pkg__"],
    )

    define_somc_platforms()

    for skippable in ["abl", "dtc", "abi"]:
        bool_flag(name = "skip_{}".format(skippable), build_setting_default = False)

        native.config_setting(
            name = "skip_{}_setting".format(skippable),
            flag_values = {":skip_{}".format(skippable): "1"},
        )

        native.config_setting(
            name = "include_{}_setting".format(skippable),
            flag_values = {":skip_{}".format(skippable): "0"},
        )

def define_combined_vm_image(target, variant, vm_size_ext4):
    return

def define_extras(target, flavor = None, alias = None):
    return

def get_build_config_fragments(target):
    return []

def get_dtb_list(target):
    return []

def get_dtbo_list(target):
    return []

def get_dtstree(target):
    return None

def get_vendor_ramdisk_binaries(target, flavor = None):
    return None

def get_16K_vendor_ramdisk_binaries(target, flavor = None):
    return None

def get_gki_ramdisk_prebuilt_binary():
    return None
