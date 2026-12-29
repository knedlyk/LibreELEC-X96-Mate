# SPDX-License-Identifier: GPL-2.0-only

PKG_NAME="uwe5622-x96"
PKG_VERSION="04702f2961744ff8ce020d85b8823bfaa30d66a8"
PKG_SHA256="62fac87124cdab534a6261347b92adb59c8c4ffb7cc992662348f09c4b752bc8"
PKG_LICENSE="GPL-2.0-only"
PKG_ARCH="aarch64"
PKG_SITE="https://github.com/LinuxMint-User/uwe5622-ng"
PKG_URL="${PKG_SITE}/archive/${PKG_VERSION}.tar.gz"
PKG_SOURCE_DIR="uwe5622-ng-${PKG_VERSION}"
PKG_SOURCE_NAME="uwe5622-ng-${PKG_VERSION}.tar.gz"
PKG_DEPENDS_TARGET="toolchain linux"
PKG_IS_KERNEL_PKG="yes"
PKG_TOOLCHAIN="manual"
PKG_LONGDESC="UWE5622 WiFi and Bluetooth drivers for X96 Mate"

make_target() {
  local kdir="$(kernel_path)"
  local flags='-DCONFIG_AW_BIND_VERIFY=1 -DCONFIG_CUSTOMIZE_UNISOC_FW_PATH=\"/lib/firmware/\"'

  kernel_make -C "${kdir}" \
    M="${PKG_BUILD}/unisocwcn" \
    CONFIG_AW_WIFI_DEVICE_UWE5622=y \
    KCFLAGS="${flags}" \
    modules

  kernel_make -C "${kdir}" \
    M="${PKG_BUILD}/unisocwifi" \
    UNISOC_BSP_INCLUDE="${PKG_BUILD}/unisocwcn/include" \
    KBUILD_EXTRA_SYMBOLS="${PKG_BUILD}/unisocwcn/Module.symvers" \
    modules

  kernel_make -C "${kdir}" \
    M="${PKG_BUILD}/tty-sdio" \
    CONFIG_TTY_OVERY_SDIO=m \
    UNISOC_BSP_INCLUDE="${PKG_BUILD}/unisocwcn/include" \
    KBUILD_EXTRA_SYMBOLS="${PKG_BUILD}/unisocwcn/Module.symvers" \
    modules
}

makeinstall_target() {
  local moddir="${INSTALL}/$(get_full_module_dir)/extra/x96-mate"
  local fwdir="${INSTALL}/$(get_full_firmware_dir)"

  (cd "${PKG_DIR}" && sha256sum -c payload.sha256) || return 1

  mkdir -p "${moddir}" "${fwdir}"

  install -m 0644 \
    "${PKG_BUILD}/unisocwcn/uwe5622_bsp_sdio.ko" \
    "${PKG_BUILD}/unisocwifi/sprdwl_ng.ko" \
    "${PKG_BUILD}/tty-sdio/sprdbt_tty.ko" \
    "${moddir}/"

  install -m 0644 \
    "${PKG_DIR}/payload/firmware/wcnmodem.bin" \
    "${PKG_DIR}/payload/firmware/wifi_2355b001_1ant.ini" \
    "${PKG_DIR}/payload/firmware/bt_configure_pskey.ini" \
    "${PKG_DIR}/payload/firmware/bt_configure_rf.ini" \
    "${fwdir}/"

  install -Dm0755 \
    "${PKG_DIR}/payload/bluetooth/hciattach_opi" \
    "${INSTALL}/usr/bin/hciattach_opi-x96"
}

# X96 Mate wireless services
post_makeinstall_target() {
  install -d "${INSTALL}/usr/libexec/x96-mate" "${INSTALL}/usr/lib/systemd/system"
  install -m 0755 "${PKG_DIR}"/scripts/*.sh "${INSTALL}/usr/libexec/x96-mate/"
  install -m 0644 "${PKG_DIR}"/system.d/x96mate-*.service "${PKG_DIR}"/system.d/x96mate-*.timer "${INSTALL}/usr/lib/systemd/system/"
  install -Dm0644 "${PKG_DIR}/system.d/iwd.service.d/90-x96mate.conf" "${INSTALL}/usr/lib/systemd/system/iwd.service.d/90-x96mate.conf"
  enable_service x96mate-wifi.service
  enable_service x96mate-wireless.timer
}
