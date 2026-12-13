# SPDX-License-Identifier: GPL-2.0-only
# The LuCI app provides the sole init script and UCI file, with uppercase A/G/H.
include $(TOPDIR)/rules.mk

PKG_NAME:=adguardhome
PKG_VERSION:=1.0.2
PKG_RELEASE:=1
PKG_LICENSE:=GPL-3.0-only
PKG_SOURCE:=$(PKG_NAME)-$(PKG_VERSION)-linux-arm64.tar.gz
PKG_SOURCE_URL:=https://github.com/AdguardTeam/AdGuardHome/releases/download/v$(PKG_VERSION)
PKG_SOURCE_URL_FILE:=AdGuardHome_linux_arm64.tar.gz
PKG_HASH:=811d8c8a0ef66cc2950b98b0becf62d2f065b0306d2d8b5fba4f60c763ea0835

include $(INCLUDE_DIR)/package.mk

define Package/adguardhome
  SECTION:=net
  CATEGORY:=Network
  TITLE:=AdGuard Home (official Linux arm64 build)
  URL:=https://github.com/AdguardTeam/AdGuardHome
  DEPENDS:=@aarch64 +ca-bundle
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	tar -xzf $(DL_DIR)/$(PKG_SOURCE) -C $(PKG_BUILD_DIR)
endef

define Build/Configure
endef

define Build/Compile
endef

# Keep the signed upstream Go executable byte-for-byte intact.
RSTRIP:=:
define Package/adguardhome/install
	$(INSTALL_DIR) $(1)/usr/bin/AdGuardHome
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/AdGuardHome/AdGuardHome $(1)/usr/bin/AdGuardHome/AdGuardHome
	$(INSTALL_DATA) $(PKG_BUILD_DIR)/AdGuardHome/LICENSE.txt $(1)/usr/bin/AdGuardHome/LICENSE.txt
endef

$(eval $(call BuildPackage,adguardhome))
