"""Sony platforms: //msm-kernel:<soc>_<platform>, see kernel.bzl.

The names are the ones of the device trees (//devicetree:<platform>_dt) and
of common-kernel/<platform> in the Android tree.
"""

load(":somc/asahi/asahi.bzl", "ASAHI")
load(":somc/columbia/columbia.bzl", "COLUMBIA")
load(":somc/elbe/elbe.bzl", "ELBE")
load(":somc/nagara/nagara.bzl", "NAGARA")
load(":somc/yodo/yodo.bzl", "YODO")

PLATFORMS = {
    "asahi": ASAHI,
    "columbia": COLUMBIA,
    "elbe": ELBE,
    "nagara": NAGARA,
    "yodo": YODO,
}
