# Texas Instruments AM67A quad core 4GB LPDDR4 32GB eMMC WiFi BT GBE USB3 PCIe HDMI CAN 4TOPS
BOARD_NAME="T3 Gemstone O1"
BOARD_VENDOR="t3gemstone"
BOARDFAMILY="k3"
BOARD_MAINTAINER=""
INTRODUCED="2025"
BOOT_SOC="j722s"
BOOTCONFIG="am67a_t3_gem_o1_a53_defconfig"
BOOTFS_TYPE="fat"
BOOT_FDT_FILE="ti/k3-am67a-t3-gem-o1.dtb"
TIBOOT3_BOOTCONFIG="am67a_t3_gem_o1_r5_defconfig"
TIBOOT3_FILE="tiboot3-j722s-hs-fs-evm.bin"
DEFAULT_CONSOLE="serial"
SERIALCON="ttyS2"
KERNEL_TARGET="vendor,vendor-rt"
KERNEL_TEST_TARGET="vendor"
ATF_PLAT="k3"
ATF_BOARD="lite"
OPTEE_ARGS=""
OPTEE_PLATFORM="k3-am62x"
PACKAGE_LIST_BOARD="bluez"

# Use the out-of-tree DKMS Rogue driver; TI builds the J722S GPU stack under the AM62P name.
TI_DEBPKGS_FALLBACK_SUITES=("noble")
TI_PACKAGES+=(
	"ti-img-rogue-driver-am62p-dkms"
	"ti-img-rogue-umlibs-am62p"
	"ti-img-rogue-tools-am62p"
	"ti-img-rogue-firmware-am62p"
)
if [[ "${RELEASE}" == "bookworm" ]]; then
	TI_PACKAGES+=("mesa-vulkan-drivers" "libgl1-mesa-dri")
fi

# TI's U-Boot has no T3 Gemstone O1 support yet; use the board vendor fork.
function post_family_config__t3_gem_o1_uboot() {
	declare -g BOOTSOURCE="https://github.com/t3gemstone/u-boot"
	declare -g BOOTBRANCH="commit:415b470467443568eaf46270c01e446f7e448acd" # v2025.04-rc3-t3-gem-o1
	declare -g BOOTPATCHDIR="u-boot-t3-gem-o1"
	# artifact-uboot.sh hashes neither the firmware nor the R5 config; fold them in
	# so a TI firmware bump cannot reuse a cached tiboot3.bin.
	declare -g UBOOT_HASH_EXTRA="ti-linux-firmware-${TI_LINUX_FIRMWARE_BRANCH##*:}-${TIBOOT3_BOOTCONFIG}"
}

# ARCH_K3 selects FIT_SIGNATURE, which turns LEGACY_IMAGE_FORMAT off; without it
# U-Boot hands the uInitrd built by update-initramfs to the kernel with its
# 64-byte mkimage header still attached ("invalid magic at start of compressed
# archive"). Legacy images are unsigned, so this also accepts an unsigned initrd.
function post_config_uboot_target__t3_gem_o1_legacy_image_format() {
	display_alert "${BOARD}" "Enabling CONFIG_LEGACY_IMAGE_FORMAT for uInitrd" "info"
	run_host_command_logged scripts/config --enable CONFIG_LEGACY_IMAGE_FORMAT
}

# The board DT enables the MCU and MAIN R5F and both C7x cores; give them the TI
# IPC echo firmware the kernel's remoteproc driver auto-boots. Fetch the firmware
# here, the U-Boot build that also fetches it is skipped when its artifact is cached.
function post_family_tweaks__t3_gem_o1_remoteproc_firmware() {
	display_alert "${BOARD}" "Installing J722S remoteproc firmware" "info"
	# subshell, as in k3_common.inc: fetch_from_repo changes the working directory
	(fetch_from_repo "https://github.com/TexasInstruments/ti-linux-firmware" "ti-linux-firmware" "${TI_LINUX_FIRMWARE_BRANCH}")

	declare src="${SRC}/cache/sources/ti-linux-firmware/ti-ipc/j722s"
	[[ -d "${src}" ]] || exit_with_error "J722S IPC firmware not found" "${src}"

	run_host_command_logged mkdir -p "${SDCARD}/lib/firmware/ti-ipc/j722s"
	run_host_command_logged cp -v "${src}"/* "${SDCARD}/lib/firmware/ti-ipc/j722s/"

	# firmware-name values from k3-j722s-main.dtsi; the ELF load addresses match
	# the board DT carve-outs (0xa1/0xa2/0xa3/0xa4).
	declare -A fw_map=(
		["j722s-mcu-r5f0_0-fw"]="ipc_echo_test_mcu2_0_release_strip.xer5f"
		["j722s-main-r5f0_0-fw"]="ipc_echo_test_mcu3_0_release_strip.xer5f"
		["j722s-c71_0-fw"]="ipc_echo_test_c7x_1_release_strip.xe71"
		["j722s-c71_1-fw"]="ipc_echo_test_c7x_2_release_strip.xe71"
	)
	declare name target
	for name in "${!fw_map[@]}"; do
		target="ti-ipc/j722s/${fw_map[${name}]}"
		[[ -f "${SDCARD}/lib/firmware/${target}" ]] || exit_with_error "Missing remoteproc firmware" "${target}"
		run_host_command_logged ln -sfn "${target}" "${SDCARD}/lib/firmware/${name}"
	done
}

# The in-tree powervr DRM driver would race the DKMS pvrsrvkm for the GPU. The
# k3 kernel is shared with other boards, so blacklist the module instead of
# disabling DRM_POWERVR in the kernel config.
function post_family_tweaks__t3_gem_o1_blacklist_powervr() {
	display_alert "${BOARD}" "Blacklisting the in-tree powervr driver" "info"
	run_host_command_logged mkdir -p "${SDCARD}/etc/modprobe.d"
	cat <<- 'EOF' > "${SDCARD}/etc/modprobe.d/blacklist-powervr.conf"
		# TI's out-of-tree pvrsrvkm (ti-img-rogue-driver-am62p-dkms) drives the GPU
		blacklist powervr
	EOF
}

# The RTL8822CS config in armbian-firmware sets the Bluetooth UART to 2 Mbaud.
# The 48 MHz K3 UART clock cannot make that rate: it gives 1.846 Mbaud, and the
# firmware download times out. Override the config with a 1.5 Mbaud copy; only
# the baud field (bytes 9-12) changes, 0x00005002 to 0x04928002.
function post_family_tweaks_bsp__t3_gem_o1_bt_uart_config() {
	display_alert "${BOARD}" "Installing the 1.5 Mbaud RTL8822CS Bluetooth config" "info"
	run_host_command_logged install -Dm644 "${SRC}/packages/bsp/t3-gem-o1/rtl_bt/rtl8822cs_config.bin" \
		"${destination}/lib/firmware/updates/rtl_bt/rtl8822cs_config.bin"
}
