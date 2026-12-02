# Veeam Software Appliance ISO Automation Tool

[![PowerShell](https://img.shields.io/badge/PowerShell-7%2B-blue.svg)](https://docs.microsoft.com/en-us/powershell/)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Windows%20%7C%20macOS%20%7C%20Linux-lightgrey.svg)](#prerequisites)
[![Veeam](https://img.shields.io/badge/Veeam-v13.2-00B336.svg)](https://www.veeam.com/)

> 🚀 **Enterprise-grade PowerShell automation tool for customizing Veeam Software Appliance ISO files.**

## Overview

This advanced PowerShell script automates the customization of Veeam Software Appliance ISO files, enabling fully automated, unattended appliance deployments with enterprise-grade, reusable configurations. It supports JSON configuration loading, out-of-place ISO modification, advanced logging, and optional IS backup creation. Network, security, and monitoring details can be configured to fit enterprise environments.

- Tested on build 13.0.0.4967_20250822 & 13.0.1.180_20251101 & 13.0.1.2067_20260310 & 13.1.0.411 (legacy patched-ISO mode)
- Tested on build 13.2.0.193 (seed ISO mode)
- **Two modes since v2.10**: the default **seed ISO** mode builds a small cloud-init ISO (`cidata`) that you attach next to the untouched Veeam ISO (Veeam **13.2.0.193 or later**). The **legacy** mode (`"LegacyISOPatch": true`) keeps patching the Veeam ISO for older builds and for features the Veeam answer file cannot express.
- For Auto-Deployment PowerShell exemple : [Powershell Folder](https://github.com/BaptisteTellier/autodeploy/tree/main/legacy/powershell)
- For Packer remote kickstart exemple : [Packer Folder](https://github.com/BaptisteTellier/autodeploy/tree/main/legacy/packer)
- Youtube video - French audi with Eng Sub : [Part 1](https://www.youtube.com/watch?v=Ri877QyX6i8) [Part 2](https://www.youtube.com/watch?v=fIvcHSPhUUM) [Part 3](https://www.youtube.com/watch?v=MwQcrLufKDU) [Part 4](https://www.youtube.com/watch?v=O56TzfvDNT0) [Part 5](https://www.youtube.com/watch?v=-LA9wKzujyA) 
---

## What's New (v2.10)
- **New default: cloud-init seed ISO (BREAKING)**: without `LegacyISOPatch`, the script no longer opens the Veeam ISO. It writes `<Hostname>_seed.iso` (volume label `cidata`, a few KB) containing the Veeam autoinstall file, `user-data` (Host Management answer file), `meta-data` and, for static IP, `network-config`, as documented by Veeam for build 13.2.0.193. See [Quick Start (seed ISO)](#quick-start-seed-iso-veeam-1320193).
- **`LegacyISOPatch`**: set `"LegacyISOPatch": true` to keep the patched-ISO flow. Its output is unchanged.
- **Migration**: a v2.9 JSON contains legacy-only keys (`SourceISO`, `GrubTimeout`, ...), so it now fails with a message listing them. Add `"LegacyISOPatch": true` to keep the old behavior, or remove those keys to switch to seed mode. A key of the other mode is always rejected when present, whatever its value.
- **New seed-mode keys**: `SeedISO`, `InstallMode` (`install` / `reinstall` / `none`), `MacAddress`, `InterfaceName` (experimental), `NtpStrict`, `VeeamAdminIsTempPassword`, `VeeamSoIsTempPassword`, `DomainAddress`, `DomainOneTimePassword`, `DomainKerberosTicketBase64`, `DomainComputerOU`, `Users` (extra accounts and API keys). Samples: `seed-reference.jsonc` (every key and account type, commented), `seed-vsa-dhcp.json`, `seed-vsa-static.json`, `seed-via.json`, `seed-viahr.json`.
- **Passwords are hashed in the seed ISO**: write cleartext passwords in the JSON; seed mode checks them against the Veeam policy, then writes each one (veeamadmin, veeamso, `Users[]`) as a SHA-512 crypt hash with `isPasswordCrypted: true`. See [Passwords in the seed ISO](#passwords-in-the-seed-iso).
- **Static IP without a MAC address (experimental)**: `InterfaceName` (for example `eth0`, `ens192`) instead of `MacAddress`. Outside Veeam's documented format.
- **Legacy files moved to `legacy/`**: the patched-ISO samples (`production-config.json`, `static.json`, `vhr.json`, `viaproxy.json`, `viascsi.json`), the Hyper-V lab scripts (`powershell/`), the Packer example (`packer/`) and the old sample logs (`log/`). Run them with `-ConfigFile "legacy/<file>.json"`; the seed samples stay at the root.
- **Seed mode validates before writing**: password policy, Base32 MFA keys, recovery token GUID, hostname, IPv4 addresses and gateway-in-subnet, MAC address, domain join, `Users[]` structure. Messages name the key, never the value.
- **Seed mode does not use the legacy defaults for secrets or network**: `VeeamAdminPassword` and `Hostname` are required; absent secrets are left out; `UseDHCP` defaults to `true`.
- **Lab samples**: `legacy/powershell/viaproxy.json` and `legacy/powershell/vhr.json` had `NodeExporter: true`, which fails on VIA since v2.8; set to `false`.
- **Configuration restore removed (BREAKING)**: the `RestoreConfig` / `ConfigPasswordSo` JSON keys, the `conf/` folder (`unattended.xml`, `veeam_addsoconfpw.sh`, sample `.bco`) and the `offline_repo/` RPM bundle (oathtool/curl) are gone. A JSON with `"RestoreConfig": true` now makes the script fail; with `false` (or `ConfigPasswordSo`) the keys are only reported as unknown and ignored. To restore a configuration, follow the [Veeam unattended restore procedure](https://helpcenter.veeam.com/docs/vbr/userguide/restore_vbr_linux_edit.html?ver=13) after deployment.
- **`vcsp/` helper scripts removed**: they were not used by `autodeploy.ps1` (VCSP connection is done with the `VCSP*` JSON keys).

## What's New (v2.9)
- **New JSON key `HostsEntries`** (array of strings, default `[]`): extra lines appended to `/etc/hosts` on the appliance, written in ordinary Linux hosts-file syntax (`<ip> <name> [alias...]`). Works on all appliance types. Comment lines (`# ...`) are passed through. A single entry may also be given as a bare string. Empty or absent leaves `/etc/hosts` exactly as the image ships it.
  - Entries are **appended**, never replacing the file: the stock `127.0.0.1 localhost ...` and `::1 localhost ...` lines are preserved, since removing them breaks local name resolution on the appliance.
  - The block is written early in the chroot `%post`, so `/etc/hosts` is in place before Veeam Host Manager configuration runs.
- **Fix: `CFGOnly` no longer rewrites your source ISO.** Extraction used `-dev` (which acquires the drive read-write) together with `-boot_image any replay` (which marks the boot setup as a pending change), so xorriso committed a new session on exit. Because `CFGOnly` forces in-place mode with no working copy, every "CFG only" run appended ~2.5 MiB to the original ISO. Extraction now uses `-indev` (read-only) and drops the boot-image handling it never needed; `replay` stays in the commit step, which is the one that legitimately writes.

## What's New (v2.8)
- **Breaking change** this version works only with 13.1 build
- **Cross-platform (macOS / Linux natif)**: the script now runs natively on macOS and Linux (`xorriso` is called directly); Windows still uses WSL. Thanks @k00laidIT (PR #6).
- **Boot record fix**: ISOs are written with `-boot_image any replay` (instead of `keep`), preserving the isohybrid MBR + boot-info-table so modified ISOs also boot from a `dd`'d USB stick (previously: virtual media only). Thanks @k00laidIT (PR #6)
- **Support for VSA 13.1**: 4 new JSON keys for the Host Manager init config (VSA workflow only). All default-off so v2.7 JSONs keep working as-is.
  - `ExternalManagersInstallationEnabled` (bool, default `false`) -> rendered as `externalManagersInstallation.enabled=true|false` in `/etc/veeam/vbr_init.cfg`
  - `ExternalManagersInstallationTimeout` (int seconds, default `3600` = 60 min) -> rendered as `externalManagersInstallation.timeout=<sec>`
  - `HighAvailabilityEnabled` (bool, default `false`) -> rendered as `highAvailability.enabled=true|false`
  - `HighAvailabilityTimeout` (int seconds, default `3600` = 60 min) -> rendered as `highAvailability.timeout=<sec>`
- **NodeExporter refactor (BREAKING, VSA 13.1+ required)**: `node_exporter` is now built-in to VSA 13.1 via Veeam Backup & Replication. The script no longer copies an `offline_repo/`, no longer installs the RPM, no longer creates a systemd unit, and no longer opens firewall port 9100. Activation is now a one-liner: `Set-VBRNodeExporterOptions -EnableMetricsSharing` (via the existing `NodeExporter` JSON key, default `false`). Verification endpoint changes from `http://<VSA>:9100/metrics` to `http://<VSA>/metrics` (port 80, or 443 with TLS).
- **New JSON key `NodeExporterTLSEnabled`** (bool, default `false`). When `true`, runs `Set-VBRNodeExporterOptions -EnableMetricsSharing -EnableTLS` so the metrics endpoint switches from HTTP to HTTPS (`https://<VSA>/metrics`). Only effective when `NodeExporter=true`.
- **NodeExporter is now VSA-only (BREAKING)**: `Set-VBRNodeExporterOptions` is a VBR cmdlet that does not exist on VIA/VIAiscsi/VIAHR appliances. Setting `NodeExporter=true` on those workflows now throws early (same pattern as `VCSPConnection`/`LicenseVBRTune`/`RestoreConfig`). VIA appliance node_exporter configuration will be piloted by the VSA in a future release.
- **applianceRole.role auto-injection for VIA appliances**: VSA 13.1 replaces the GRUB-based role selection with a declarative line in `/etc/veeam/vbr_init.cfg`. The script now auto-emits this line based on `ApplianceType`: `VIA` -> `applianceRole.role=vbproxy`, `VIAiscsi` -> `applianceRole.role=vbproxy` + `applianceRole.iSCSI=true`, `VIAHR` -> `applianceRole.role=veeam-lhr`. VSA omits the line (it has a dedicated ISO).
- **`ApplianceType=VIAVMware` renamed to `VIAiscsi`**: the iSCSI / NVMe-TCP proxy workflow is now identified as `VIAiscsi` in JSON. Update your JSON files accordingly. The new `viascsi.json` example file is provided.
- **New JSON key `VIASingleDisk` (VIA-only)**: bool, default `false`. When `true`, the script selects the "Single-Disk Deployment" GRUB menu entry as the boot default instead of the standard "Standard (Multi-Disk) Deployment" label. The Single-Disk entry installs by wiping all devices (kernel passes `inst.vsingledisk`). Applies to `VIA`, `VIAiscsi`, `VIAHR` — throws on `VSA` (which has its own ISO without a Single-Disk entry). The GRUB regex that injects `inst.assumeyes` was broadened so both the Standard and Single-Disk kernel lines get the non-interactive flag.

## What's New (v2.7)
- **JSON-only mode (BREAKING)**: `-ConfigFile` is now the only CLI argument; all other settings MUST come from the JSON file. CLI overrides are no longer supported.
- Built-in defaults are applied first; any key present in the JSON overrides them. Keys absent from the JSON keep their default value.
- Unknown JSON keys are logged as warnings (typo detection).
- `NtpServer` JSON key now accepts an array of servers (e.g. `["ntp1.example.local", "ntp2.example.local"]`) rendered as `ntp.servers=ntp1;ntp2` in the kickstart. Single-string form remains supported (backward-compatible).

## What's New older are moved to archive folder



---

## Features

- Load configuration from JSON for reproducible deployments
- **Seed ISO mode (default, 13.2+)**: generate a cloud-init `cidata` ISO next to the untouched Veeam ISO, with extra users, API keys and domain join
- **Legacy mode** (`LegacyISOPatch: true`): patch the Veeam ISO for older builds
- Cross-platform: Windows (WSL), macOS, Linux
- APPLIANCE TYPE SELECTION: Support for VSA, VIA, VIAiscsi, and VIAHR appliances with dedicated deployment workflows
- Modify ISO files (create custom copies or modify in place)
- Automated GRUB and Kickstart configuration injection
- DHCP and static IP support, validated in script
- Regional keyboard & timezone settings
- Secure password and MFA configuration for Veeam accounts
- (optional) node_exporter enablement
- (optional) Service Provider (VCSP) integration for v13.0.1+
- (optional) VBR licensing import and VBR tunning exemple such as Syslog server addition
- (optional) Debug mode (enable root and ssh)
- Enterprise-level logging and error handling

---

## Disclaimer : Before you edit your ISO
Installing additional Linux packages, third-party applications, or changing OS settings (other than those that can be controlled via the Veeam Host Management Console) on the Veeam Appliances is not supported. Veeam Customer Support cannot provide technical support for appliances with unsupported modifications due to their unpredictable impact on the appliance's security, stability, and performance.

https://www.veeam.com/kb4772

---

## Prerequisites

### System Requirements
- **Operating System**: one of
    - Windows 10/11 or Windows Server 2016+, with WSL (Ubuntu/Debian recommended)
    - macOS
    - Linux (Ubuntu/Debian, or RHEL/Rocky/Alma)
- **PowerShell**: Version 7 or higher
- **Memory**: Minimum 4GB RAM (8GB recommended for large ISOs)
- **Storage**: At least 14GB free space for ISO manipulation

### Software Dependencies

`xorriso` is the only external dependency. On Windows it runs inside WSL; on macOS and Linux
the script calls it directly.

| Platform | Install command |
|---|---|
| Windows (in WSL) | `wsl sudo apt-get update && wsl sudo apt-get install -y xorriso` |
| macOS | `brew update && brew install xorriso` |
| Ubuntu/Debian | `sudo apt-get update && sudo apt-get install -y xorriso` |
| RHEL/Rocky/Alma | `sudo dnf install -y xorriso` |

**PowerShell configuration:**
- Run with an appropriate execution policy
- Confirm your setup:
    ```
    # Windows: check WSL is accessible
    wsl --version

    # macOS / Linux: check xorriso is on your PATH
    xorriso -version
    ```

### Optionnal Dependencies
**VBR tunning : License file**
- `license` folder at / of the folder where you run the script
- `xxx.lic` file inside the folder and `xxx.lic` for the `LicenseFile` parameter
- `LicenseVBRTune` set to `$true`

**node_exporter**
- No extra files required -- node_exporter ships with VSA 13.1+ and is enabled via VBR cmdlet.
- VSA-only feature; setting `NodeExporter=true` on VIA/VIAiscsi/VIAHR throws.

**Veeam Service Provider support**
- fill json parameters starting with VCSP

---

## Quick Start (seed ISO, Veeam 13.2.0.193+)

> Seed mode needs **Veeam 13.2.0.193 or later**. For older builds use the legacy mode below.

1. Copy one of the samples and edit it: `seed-vsa-dhcp.json` (minimal), `seed-reference.jsonc` (every key, account type and option, with comments; PowerShell 7 accepts comments in the JSON), `seed-vsa-static.json`, `seed-via.json`, `seed-viahr.json`. Only `Hostname` and `VeeamAdminPassword` are required.

2. Run the script (no Veeam ISO needed in the folder):

    ```powershell
    .\autodeploy.ps1 -ConfigFile "seed-vsa-dhcp.json"
    ```

3. Deploy (VM):
    1. Attach the **Veeam ISO** and the **seed ISO** to two CD/DVD drives. Boot order: disk first (a blank disk falls through to the DVD).
    2. Boot: the installer reads the autoinstall file and installs without prompts.
    3. After the install, detach the **Veeam ISO** (keep the seed) and boot from the system disk. cloud-init applies the answer file.
    4. When the console shows the appliance address, detach the seed ISO and **delete the file**: it still contains MFA keys, tokens, API keys and the license in cleartext (passwords are hashed).

    > Every boot from the Veeam ISO while the seed (with its autoinstall file) is attached **erases the disks**.
    > Physical server: copy the seed files to a FAT32 USB drive labelled `CIDATA` instead of attaching the ISO.

**Static IP**: set `"UseDHCP": false` with `StaticIP`, `Subnet`, `Gateway`, `DNSServers` and the adapter `MacAddress` (Veeam's `network-config` matches the adapter by MAC; pin a static MAC on platforms that assign one at first boot, e.g. Hyper-V). If the configuration is wrong, the appliance silently falls back to DHCP: a DHCP address on the console means the MAC did not match.

**Static IP without the MAC (experimental)**: set `InterfaceName` instead of `MacAddress` to the Linux name of the adapter, as shown on the appliance console after a first DHCP install. Only that adapter gets the IP. This is outside Veeam's documented `network-config` format: if the console shows a DHCP address, use `MacAddress`.

Typical name of the first adapter on a Rocky Linux 9 guest (not verified on every platform; the console is the reference):

| Platform | Adapter | Typical name |
|----------|---------|--------------|
| VMware vSphere / ESXi | vmxnet3 | `ens192` (`ens160` on some VM versions) |
| VMware Workstation | e1000 / e1000e | `ens33` (vmxnet3: `ens160`) |
| Microsoft Hyper-V | synthetic | `eth0` |
| Nutanix AHV | virtio | `ens3` |
| Proxmox VE | virtio, i440fx (default) | `ens18` (q35: `enp6s18`) |
| XCP-ng | Xen netfront | `eth0` (newer systemd: `enX0`) |
| Physical server | | `eno1`, `enp1s0f0`… (depends on the board) |

#### Passwords in the seed ISO

Write every password in cleartext in the JSON. Seed mode checks each one against the Veeam password policy and checks that they are all different, then writes it to the answer file as a SHA-512 crypt hash (`$6$`, 5000 rounds, random 16-character salt) with `isPasswordCrypted: true`, which Veeam's answer file documents for crypt(3) hashes: the accounts log in with the cleartext password. Do not put hashes in the JSON (a password that starts like a crypt hash, such as `$6$`, is rejected) and do not set `isPasswordCrypted` (rejected too).

Still in cleartext in the seed ISO, because the appliance needs the values themselves: MFA secret keys, the Security Officer recovery token, API key values, the domain one-time password or Kerberos ticket, and the license. Delete the seed ISO after use.

To check a hash, take the salt between the second and third `$` and run `openssl passwd -6 -salt <salt>`: it prints the same hash for the same password.

**Already installed appliance / OVA / Hyper-V template**: set `"InstallMode": "none"` to build a configuration-only seed (no autoinstall file).

**Reinstall** (`"InstallMode": "reinstall"`): the disk already boots an appliance, so boot **once from the Veeam ISO** (not disk first), then detach it and boot from disk with the seed still attached.

**Migrating a v2.9 static-IP JSON**: seed mode defaults to DHCP, so set `"UseDHCP": false` explicitly and add `MacAddress`. A JSON with `StaticIP`/`Subnet`/`Gateway`/`MacAddress` but no `UseDHCP` is rejected.

**vSphere without an ISO**: Veeam also reads `user-data` from the VM advanced parameters `guestinfo.userdata` (Base64) and `guestinfo.userdata.encoding` = `base64`. Extract `user-data` from the seed ISO and encode it:

```powershell
[Convert]::ToBase64String([IO.File]::ReadAllBytes("C:\cloud-init\user-data"))
```

**Not available in seed mode** (legacy only): `KeyboardLayout`, `Timezone`, `HostsEntries`, `Debug`, `NodeExporter`, `SyslogServer`, `VCSP*`, `GrubTimeout`. Multi-NIC, VLAN, bonding and IPv6 static configuration are not documented by Veeam for `network-config`.

---

## Quick Start (legacy: patched ISO)

> Add `"LegacyISOPatch": true` to the JSON. All legacy samples in `legacy/` (`production-config.json`, `static.json`, `viaproxy.json`, `viascsi.json`, `vhr.json`, `powershell/*.json`) already have it.

### Using JSON Configuration (Required)

> Since v2.7, the JSON config file is **mandatory**. `-ConfigFile` is the only CLI argument the script accepts; every other setting MUST be defined in the JSON.

1. Create a JSON configuration file like the example below or download it from the repo :

    ```
    {
    "LegacyISOPatch": true,
    "SourceISO": "VeeamSoftwareAppliance_13.0.1.180_20251101.iso",
    "OutputISO": "",
    "ApplianceType": "VSA",
    "InPlace": false,
    "CreateBackup": true,
    "CleanupCFGFiles": true,
    "CFGOnly": false,
    "GrubTimeout": 0,
    "KeyboardLayout": "fr",
    "Timezone": "Europe/Paris",
    "Hostname": "veeam-backup",
    "UseDHCP": false,
    "StaticIP": "192.168.1.30",
    "Subnet": "255.255.255.0",
    "Gateway": "192.168.1.1",
    "DNSServers": ["192.168.1.64", "8.8.4.4"],
    "VeeamAdminPassword": "123q123Q123!123",
    "VeeamAdminMfaSecretKey": "JBSWY2DPEHPK2PXP",
    "VeeamAdminIsMfaEnabled": "true",
    "VeeamSoPassword": "123w123W123!123",
    "VeeamSoMfaSecretKey": "JBSWY2DPEHPK2PXP",
    "VeeamSoIsMfaEnabled": "true",
    "VeeamSoRecoveryToken": "12345678-90ab-cdef-1234-567890abcdef",
    "VeeamSoIsEnabled": "true",
    "NtpServer": ["time.nist.gov", "0.fr.pool.ntp.org"],
    "NtpRunSync": "true",
    "HostsEntries": ["10.10.0.10   vbr01 vbr01.lab.local"],
    "ExternalManagersInstallationEnabled": false,
    "ExternalManagersInstallationTimeout": 1800,
    "HighAvailabilityEnabled": false,
    "HighAvailabilityTimeout": 28800,
    "NodeExporter": false,
    "NodeExporterTLSEnabled": false,
    "LicenseVBRTune": false,
    "LicenseFile": "Veeam-100instances-entplus-monitoring-nfr.lic",
    "SyslogServer": "",
    "VCSPConnection": false,
    "VCSPUrl": "",
    "VCSPLogin": "",
    "VCSPPassword": "",
    "Debug": false
    }
    ```

2. Place the script, ISO, and JSON in the same directory.

3. Run:
    `
    .\autodeploy.ps1 -ConfigFile "legacy/production-config.json"
    `
4. See [Powershell Folder](https://github.com/BaptisteTellier/autodeploy/tree/main/legacy/powershell) for Auto-Deployment PowerShell Exemple :

- Create-ISO.ps1 - Generates multiple bootable ISO images for Veeam appliances ( VSA + VIA Proxy + VIA Hardened Repository )
- AutoProvisionning.ps1 - Add ISO to VMs, change boot order to DVD-ROM and starts Hyper-V VMs
- Install-VeeamInfra.ps1 - Configures Veeam infrastructure components (VIA Proxy + VIA Hardened Repository)

---

## Configuration Parameters

> All keys below are **JSON config keys** (since v2.7). The only CLI argument is `-ConfigFile <path-to-json>`. Any key omitted from the JSON keeps its built-in default.
>
> **Modes (v2.10)**: each key belongs to one mode. A key of the other mode present in the JSON makes the script fail.
>
> | Mode | Keys |
> |---|---|
> | Both | `LegacyISOPatch`, `ApplianceType`, `Hostname`, `UseDHCP`, `StaticIP`, `Subnet`, `Gateway`, `DNSServers`, `VeeamAdmin*` / `VeeamSo*` (except the seed-only ones below), `NtpServer`, `NtpRunSync`, `HighAvailability*`, `ExternalManagersInstallation*`, `LicenseVBRTune`, `LicenseFile`, `VIASingleDisk` |
> | Legacy only | `SourceISO`, `OutputISO`, `InPlace`, `CreateBackup`, `CleanupCFGFiles`, `CFGOnly`, `GrubTimeout`, `KeyboardLayout`, `Timezone`, `HostsEntries`, `Debug`, `NodeExporter`, `NodeExporterTLSEnabled`, `SyslogServer`, `VCSPConnection`, `VCSPUrl`, `VCSPLogin`, `VCSPPassword` |
> | Seed only | see [Seed-mode Parameters](#seed-mode-parameters) |
>
> In seed mode the defaults in the tables below do **not** apply to secrets and network keys: see [Seed-mode Parameters](#seed-mode-parameters).

### Seed-mode Parameters

| Parameter | Type | Description | Default (seed mode) |
|-----------|------|-------------|---------------------|
| LegacyISOPatch | Bool | `false`: build a seed ISO. `true`: patch the Veeam ISO (legacy). | false |
| SeedISO | String | Output file name in the working folder (no folder part). Must not exist yet. | `<Hostname>_seed.iso` |
| InstallMode | String | `install` (wipe all disks, install), `reinstall` (reinstall OS, keep data disk), `none` (configuration only, no autoinstall file) | install |
| Hostname | String | **Required.** DNS label, 63 chars max (15 with `DomainAddress`). Written to `meta-data`. | _(none)_ |
| VeeamAdminPassword | String | **Required.** Cleartext; written to the seed as a SHA-512 crypt hash. | _(none)_ |
| UseDHCP | Bool | DHCP on every adapter. With `false`, `StaticIP`, `Subnet`, `Gateway`, `DNSServers` and one of `MacAddress` / `InterfaceName` are required. | true |
| MacAddress | String | MAC of the adapter that gets the static IP, `00:50:56:00:00:01` form. | _(none)_ |
| InterfaceName | String | Experimental. Linux name of the adapter that gets the static IP (`eth0`, `ens192`…), when the MAC is unknown. Not with `MacAddress`. | _(none)_ |
| VeeamAdminMfaSecretKey / VeeamSoMfaSecretKey | String | 16 Base32 characters (A-Z, 2-7). Omitted: MFA is configured at first login. | _(omitted)_ |
| VeeamAdminIsTempPassword / VeeamSoIsTempPassword | Bool | Change password at first login. Not allowed with an MFA secret key. | false |
| VeeamSoIsEnabled | Bool | `false`: no Security Officer; the other `VeeamSo*` keys are ignored. On `VIAHR`, MFA is then mandatory for veeamadmin and Host Administrators. | true |
| VeeamSoPassword / VeeamSoRecoveryToken | String | Omitted when empty. Token: GUID `8-4-4-4-12` without braces. | _(omitted)_ |
| NtpServer | Array | NTP servers; the `ntp` section is omitted when empty. | `[]` |
| NtpRunSync | Bool | Sync time during configuration (recommended with MFA). | false |
| NtpStrict | Bool | `false`: continue the configuration if NTP fails. | true |
| DomainAddress | String | VSA only. Domain or DC FQDN. Needs exactly one of `DomainOneTimePassword` / `DomainKerberosTicketBase64` (domain account credentials are not supported by Veeam). | _(omitted)_ |
| DomainOneTimePassword | String | One-time password of the pre-staged computer account. | _(omitted)_ |
| DomainKerberosTicketBase64 | String | Base64 MIT Kerberos credentials cache. | _(omitted)_ |
| DomainComputerOU | String | OU for the computer account. | _(omitted)_ |
| Users | Array | Extra accounts in Veeam's native format: `name`, `password`, `role` (`Host Administrator`, `Security Officer`, `User`, `Service Account` on VSA), `description`, `isTempPassword`, `isMfaEnabled`, `mfaSecretKey`, `vbrRoles` (VSA), `apiKeys[]` (`value`, `name`, `description`, `scopes`, `validForDays`; Host Administrator only). See `seed-reference.jsonc`. | `[]` |
| HighAvailability* / ExternalManagersInstallation* | Bool / Int | VSA only. Timeouts in seconds (external managers: 604800 max). | false / 28800 (HA), 1800 (external managers): Veeam's defaults |
| LicenseVBRTune / LicenseFile | Bool / String | VSA only. Embeds `license/<LicenseFile>` as `vbrLicense.licenseBase64`. | false / _(none)_ |

### Core Parameters

| Parameter | Type   | Description                      | Default                                   | Required     |
|-----------|--------|----------------------------------|-------------------------------------------|-------------|
| `-ConfigFile` (CLI only) | String | Path to the JSON configuration file (the ONLY CLI argument) | _(none)_ | **Yes** |
| SourceISO     | String | Source ISO filename (required)    | VeeamSoftwareAppliance_13.0.0.4967_20250822.iso | Yes         |
| OutputISO     | String | Customized ISO filename           | auto (adds _customized)                   | No          |
| ApplianceType    | String | VSA, VIA, VIAiscsi, VIAHR | VSA                                       | No          |
| InPlace       | Bool   | Modify original ISO directly      | false                                     | No          |
| CreateBackup  | Bool   | Create backup for InPlace changes | true                                      | No          |
| CleanupCFGFiles| Bool  | Clean temp config files           | true                                      | No          |
| CFGOnly | Bool  | write cfg file and don't touch ISO (for cloudInit/packer)  | false                   | No          |
| GrubTimeout   | Int    | GRUB timeout (seconds)            | 10                                        | No          |
| KeyboardLayout| String | Keyboard code                     | fr                                        | No          |
| Timezone      | String | System timezone                   | Europe/Paris                              | No          |
| Hostname      | String | Hostname for appliance (15char max for Microsoft Domaine)  | veeam-server     | No          |

### Network Parameters

| Parameter   | Type     | Description                     | Default         |
|-------------|----------|---------------------------------|-----------------|
| UseDHCP     | Bool     | Use DHCP for network config     | false           |
| StaticIP    | String   | Static IP address               | 192.168.1.166   |
| Subnet      | String   | Subnet mask                     | 255.255.255.0   |
| Gateway     | String   | Gateway IP                      | 192.168.1.1     |
| DNSServers  | Array    | DNS servers (comma-separated)   | ["192.168.1.64", "8.8.4.4"] |
| HostsEntries | Array&lt;String&gt; | Extra lines appended to `/etc/hosts` (all appliance types). See [Optional Features](#optional-features). | `[]` |

### Veeam Security Appliance Parameters

| Parameter | Type | Description | Default |
|-----------|------|-------------|---------|
| VeeamAdminPassword | String | Password for Veeam admin account. Must meet complexity requirements (15+ chars with mixed case, numbers, symbols) | `123q123Q123!123` |
| VeeamAdminMfaSecretKey | String | Base32-encoded MFA secret key for admin account TOTP authentication (16-32 characters) | `JBSWY3DPEHPK3PXP` |
| VeeamAdminIsMfaEnabled | String | Enable/disable multi-factor authentication for admin account ("true"/"false") | `"true"` |
| VeeamSoPassword | String | Password for Veeam Security Officer (SO) account. Must meet same complexity requirements as admin | `123w123W123!123` |
| VeeamSoMfaSecretKey | String | Base32-encoded MFA secret key for SO account TOTP authentication | `JBSWY3DPEHPK3PXP` |
| VeeamSoIsMfaEnabled | String | Enable/disable multi-factor authentication for SO account ("true"/"false") | `"true"` |
| VeeamSoRecoveryToken | String | GUID-format recovery token for SO account emergency access and recovery scenarios | `eb9fcbf4-2be6-e94d-4203-dded67c5a450` |
| VeeamSoIsEnabled | String | Enable/disable the Security Officer account entirely ("true"/"false") | `"true"` |
| NtpServer | String OR Array&lt;String&gt; | NTP server(s) for time synchronization (FQDN or IP). Single string for one server, array for multiple — e.g. `["ntp1.example.local","ntp2.example.local"]` | `["time.nist.gov"]` |
| NtpRunSync | String | Enable automatic time synchronization on boot ("true"/"false") - if sync fails customization fails | `"true"` |

### Optional Features

#### All appliances

| Parameter | Type   | Description                                              | Default |
|-----------|--------|----------------------------------------------------------|---------|
| Debug     | Bool   | Enable root SSH access during install. **Do not use in production.** | false |
| HostsEntries | Array&lt;String&gt; | Extra lines appended to `/etc/hosts`, in Linux hosts-file syntax (`<ip> <name> [alias...]`). Comments (`# ...`) allowed. A bare string is accepted for a single entry. See [Custom /etc/hosts entries](#custom-etchosts-entries). | `[]` |

#### VSA only

| Parameter                           | Type   | Description                                                                                                                                                                                       | Default                                          |
|-------------------------------------|--------|---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------------------------------------------------|
| NodeExporter                        | Bool   | VSA 13.1+. Enables `node_exporter` metrics sharing via `Set-VBRNodeExporterOptions -EnableMetricsSharing`. Endpoint: `http://<VSA>/metrics` (port 80). Throws on VIA/VIAiscsi/VIAHR.            | false                                            |
| NodeExporterTLSEnabled              | Bool   | Enable TLS on the metrics endpoint (`https://<VSA>/metrics`). Only effective when `NodeExporter=true`.                                                                                            | false                                            |
| LicenseVBRTune                      | Bool   | Auto-install Veeam license.                                                                                                                                                                       | false                                            |
| LicenseFile                         | String | License filename (placed in the `license/` folder).                                                                                                                                               | Veeam-100instances-entplus-monitoring-nfr.lic    |
| SyslogServer                        | String | Syslog server IP.                                                                                                                                                                                 | ""                                               |
| VCSPConnection                      | Bool   | Connect to a VCSP and install the Management Agent. Requires `ExternalManagersInstallationEnabled=true` (auto-enforced).                                                                          | false                                            |
| VCSPUrl                             | String | VCSP server address.                                                                                                                                                                              | ""                                               |
| VCSPLogin                           | String | VCSP tenant login.                                                                                                                                                                                | ""                                               |
| VCSPPassword                        | String | VCSP tenant password.                                                                                                                                                                             | ""                                               |
| ExternalManagersInstallationEnabled | Bool   | VSA 13.1+. Allow installation of external managers. After the timeout expires, Veeam Host Manager automatically disables the option.                                                              | false                                            |
| ExternalManagersInstallationTimeout | Int    | VSA 13.1+. Timeout (seconds) for the external managers installation window.                                                                                                                       | 1800 (30 min)                                    |
| HighAvailabilityEnabled             | Bool   | VSA 13.1+. Enable HA mode on the appliance. After the timeout expires, Veeam Host Manager automatically disables the option.                                                                      | false                                            |
| HighAvailabilityTimeout             | Int    | VSA 13.1+. Timeout (seconds) for the HA initialization window.                                                                                                                                    | 28800 (8 h)                                      |

#### VIA only (VIA / VIAiscsi / VIAHR)

| Parameter    | Type | Description                                                                                                                                                                  | Default |
|--------------|------|------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|---------|
| VIASingleDisk | Bool | Selects the "Single-Disk Deployment" GRUB entry as the boot default (passes `inst.vsingledisk` — wipes all devices). Throws on VSA. | false |

---

### Security Notes

**Password Requirements**
- The passwords for the veeamadmin and veeamso account (and, in seed mode, every `Users[]` account) must meet the following requirements:
- 15 characters minimum
- 1 upper case character
- 1 lower case character
- 1 numeric character
- 1 special character
- No more than 4 characters of the same class in a row. For example, you cannot use more than 4 lowercase or 4 numerical characters in sequence
- The passwords for the veeamadmin, veeamso and additional accounts must be different
**NTP Configuration**
- To avoid timing issues with multifactor authentication, it is recommended to set ntp.runSync=true.
**MFA requirements**
- The multifactor authentication secret key must be specified as a 16 digit, Base32-encoded string.
- The recovery token must be specified using hexadecimal values — 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, A, B, C, D, E, F. Note that you can generate an appropriate string with the New-Guid cmdlet in Microsoft PowerShell.
**Security Officer Account**
- The SO account provides service-level access separate from the administrative account for improved security separation

### Network Security
- **IP Validation (legacy mode)**: the script does **not** validate IPv4 format for `StaticIP`, `Subnet`, `Gateway` or `DNSServers`. Values are written to the kickstart `network` line as given. The only check is that `StaticIP`, `Subnet` and `Gateway` are non-blank when `UseDHCP=false`.
- **IP Validation (seed mode)**: `StaticIP`, `Gateway` and each `DNSServers` entry must be dotted IPv4 addresses, `Subnet` a contiguous mask, the gateway inside the subnet, `MacAddress` six hex pairs, and `InterfaceName` at most 15 plain characters. These checks matter because Veeam falls back to DHCP without an error on an invalid `network-config`.
- **DNS Configuration**: Support for multiple DNS servers (joined with `,`)

### Input restrictions enforced by `Test-ParameterSafety`
Values are spliced into bash and xorriso arguments, so the script refuses (throws on) these characters:
- `VCSPUrl`, `VCSPLogin`, `VCSPPassword`: no `'` `"` `` ` `` `$`, CR or LF
- `SourceISO`, `OutputISO`, `LicenseFile`, `SeedISO`: no `'` `"` `` ` `` `$` `;` `&` `|` `<` `>`, CR or LF
- `HostsEntries` elements: no CR/LF, and no element equal to `EOF`
- `VeeamAdminPassword` is not restricted (it is written inside a quoted heredoc)
- Legacy mode: password complexity, Base32 MFA keys, the GUID recovery token format and the 15-character hostname limit are **not** checked by the script: the appliance enforces them at install time. Seed mode checks them before writing the seed ISO (API key formats, scopes and `vbrRoles` values are left to the appliance).

### File Security
- **Transcript Logging**: Comprehensive logging with timestamp and severity levels
- **Cleartext secrets in generated `.cfg`**: The generated kickstart (`vbr-ks.cfg` / `proxy-ks.cfg`) necessarily contains all Veeam passwords, MFA secret keys and recovery tokens in cleartext. With `CleanupCFGFiles=true` (default) it is deleted after the ISO is built, but it **persists** when `CFGOnly=true` or `CleanupCFGFiles=false`. Treat these `.cfg` files — and the produced ISO — as secret material and store/shred them accordingly. The `ISO_Customization.log` does **not** record credentials (only ISO/xorriso commands are logged).

---

## How Optional Feature works :

### Custom /etc/hosts entries

Available on **all** appliance types (VSA, VIA, VIAiscsi, VIAHR).

Add the entries to your JSON in ordinary Linux hosts-file syntax:

```json
"HostsEntries": [
  "10.10.0.10   vbr01 vbr01.lab.local",
  "10.10.0.11   repo01 repo01.lab.local hardened",
  "# managed by autodeploy",
  "10.10.0.12   esxi01.lab.local"
]
```

The appliance ships with this `/etc/hosts`:

```
127.0.0.1   localhost localhost.localdomain localhost4 localhost4.localdomain4
::1         localhost localhost.localdomain localhost6 localhost6.localdomain6
```

and boots with this instead:

```
127.0.0.1   localhost localhost.localdomain localhost4 localhost4.localdomain4
::1         localhost localhost.localdomain localhost6 localhost6.localdomain6

# --- autodeploy: custom entries (begin) ---
10.10.0.10   vbr01 vbr01.lab.local
10.10.0.11   repo01 repo01.lab.local hardened
# managed by autodeploy
10.10.0.12   esxi01.lab.local
# --- autodeploy: custom entries (end) ---
```

Notes:

- **Entries are appended, never substituted.** The stock `localhost` / `::1` lines stay — a great deal of local software depends on them. There is deliberately no "replace the whole file" switch.
- The marker comments make it obvious on a running appliance which lines came from autodeploy and which shipped with the image.
- Written early in the chroot `%post`, so name resolution is available to everything that runs afterwards, including Veeam Host Manager configuration.
- Entries are emitted inside a quoted heredoc, so they are written **literally** — a `$` or a backtick in an alias is not expanded while the kickstart runs as root.
- Two inputs are rejected up front, because both would corrupt the generated kickstart: an entry containing a line break, and an entry that is exactly `EOF` (the heredoc terminator).
- An entry that does not start with an IP address, or has an IP but no hostname, is **warned about and still written** — `/etc/hosts` accepts more shapes than is worth encoding as a rule, and the appliance simply ignores lines it cannot parse.
- Setting it to `[]`, or leaving the key out, means `/etc/hosts` is not touched at all.

### Node_Exporter (VSA-only, 13.1+)
- VSA 13.1+ has `node_exporter` built-in via Veeam Backup & Replication.
- Enable via JSON: `"NodeExporter": true` (default `false`).
- Optional TLS: `"NodeExporterTLSEnabled": true` switches the metrics endpoint from HTTP to HTTPS.
- Verification after deployment: visit `http://<VSA-IP>/metrics` (or `https://<VSA-IP>/metrics` with TLS).
- Setting `NodeExporter=true` on VIA / VIAiscsi / VIAHR throws early -- these appliances will be piloted by the VSA in a future release.
- No extra files required in the script directory (the previous `offline_repo/` RPM install method is gone).

### VBR Tunning
- **License Installation**: Automated license deployment and activation
- **Run custom script** : Exemple PS script : install lic and add Syslog Server
- If syslog parameters is empty, Set-VBRServerSyslog is not added

Current Exemple in the script is (`function Get-CustomVBRBlock`) : 
```
$block = @(
    "echo 'Applying license file...'",
    "pwsh -Command '",
    "Import-Module /opt/veeam/powershell/Veeam.Backup.PowerShell/Veeam.Backup.PowerShell.psd1",
    "Install-VBRLicense -Path /etc/veeam/license/$LicenseFile"
)
if ($SyslogServer) {
    $block += "Set-VBRServerSyslog -SyslogServer '$SyslogServer' -SyslogPort 514 -Protocol UDP"
}
$block += "'"
$block += "echo 'License file applied successfully'"
```

### VCSP Connection (RTM_13.0.1.180_20251101 and above)
- **VCSP Connection**: Veeam Service service provider integration with credential management & VSPC management agent flag enable
- (works with optional feature : VBR Tunning to install license)
- check `/var/log/veeam_init.log` for progression

### CFG files Only
- **CFGOnly** : Useful for Packer/CloudInit deployment, you can set parameters to $true thus the script generate only CFG files and do not edit ISO

---

## Known issues
- If you enable NtpRunSync and it fails, customization fails
- If it boots on the init wizard but it's already fully configured and you cannot go through. wait 2-3min. Then check `/var/log/veeam_init.log` (ctrl+alt+F2-F3 etc... to change TTY ) - something went wrong. **Workaround :** Reinstall

## Troubleshooting

### Making ISO

**On Windows (WSL):**
- If you just installed WSL, you need to reboot
- Ensure WSL is installed and available (`wsl --list --verbose`)
- Install `xorriso` in WSL (`sudo apt-get install xorriso`) or update it
- If you just installed WSL, you might have permission issue, reboot Windows

**On macOS / Linux:**
- Ensure `xorriso` is on your PATH (`xorriso -version`). If it is missing, the script prints the
  install command for your platform and exits.

**All platforms:**
- Confirm ISO file is located in the same directory as the script
- Use correct JSON structure with all parameters
- All parameters MUST be defined in the JSON file. Since v2.7 the only CLI argument the script accepts is `-ConfigFile`; any other CLI argument is rejected by PowerShell as unknown.
- If you use optionnal features: check prerequisite and folder structure
- Use `$CFGOnly=true` to verify your kickstart file contain all Configurations Blocks
- Check log file `ISO_Customization.log` for timestamped error messages
- to browse the ISO contents:
    - Windows: `wsl xorriso -indev "VeeamSoftwareAppliance_13.0.0.4967_20250822.iso" -ls /`
    - macOS/Linux: `xorriso -indev "VeeamSoftwareAppliance_13.0.0.4967_20250822.iso" -ls /`

### Booting ISO
- If your specified answers do not meet these requirements, the configuration process will fail. To troubleshoot errors, you can use the Live OS ISO to view the `/var/log/VeeamBackup/veeam_hostmanager/veeamhostmanager.log` file and the system logs files in the `/var/log/anaconda directory.`
- During installation and after boot, you can try CTRL+ALT+1 to 6 to change TTY, sometimes welcome wizard will dispears and you can check logs
- Post-install log and Veeam init are stored here : `/var/log/appliance-installation-logs/post-install.log` & `/var/log/veeam_init.log`
- If you enable NtpRunSync and it fails, customization fails

### Troubleshooting parameters

#### Network Configuration Validation
- **IP Format**: Ensure IP addresses match IPv4 format (xxx.xxx.xxx.xxx)
- **Subnet Masks**: Use standard subnet mask formats (255.255.255.0)
- **DNS Arrays**: Provide DNS servers as PowerShell arrays: `@("8.8.8.8", "8.8.4.4")`

#### ISO File Access
- **File Locks**: Ensure ISO files aren't mounted or locked by other applications
- **Permissions**: Verify read/write access to ISO file location
- **Path Format**: don't use paths, put the ISO in the same directory as the script. On Windows
  this avoids WSL path-translation issues; on all platforms it keeps filenames portable.

---

## Work with MFA & Recovery Token

- For MFA creation, you can use this PowerShell :
  
    `
    $MFASecret = -join ((1..16) | ForEach-Object { "ABCDEFGHIJKLMNOPQRSTUVWXYZ234567"[(Get-Random -Maximum 32)] })
    `
  
    `
    R2NV4ICF4GM274OU
    `
- For Recovery Token, you can use this PowerShell :
  
    `
    New-Guid
    `
  
    `
    16173f8b-54de-43c7-8364-da36a11ec8ab
    `
  
--

## Contributing

1. Fork this repo and create a pull request to suggest improvements.
2. Use [GitHub Issues](https://github.com/BaptisteTellier/autodeploy/issues) for bugs or feature requests.

## Support

### Documentation Resources
- [Veeam Backup & Replication Documentation](https://helpcenter.veeam.com/docs/vbr/userguide/overview.html?ver=13)
- [Veeam Software Appliance Unattended Documentation](https://helpcenter.veeam.com/docs/vbr/userguide/deployment_linux_silent_deploy_configure.html?ver=13)
- [PowerShell Documentation](https://docs.microsoft.com/en-us/powershell/)
- [Rocky Linux Kickstart Guide](https://docs.rockylinux.org/guides/automation/kickstart/)
- [Node Exporter Releases](https://github.com/prometheus/node_exporter/releases)


## Author & Stats

**Author**: Baptiste TELLIER  
**Version**: 2.10
**Creation**: November 28, 2025

![GitHub stars](https://img.shields.io/github/stars/BaptisteTellier/autodeploy)
![GitHub forks](https://img.shields.io/github/forks/BaptisteTellier/autodeploy)
![GitHub issues](https://img.shields.io/github/issues/BaptisteTellier/autodeploy)
![GitHub last commit](https://img.shields.io/github/last-commit/BaptisteTellier/autodeploy)

---

_Made with ❤️ for the Veeam community by Baptiste TELLIER and the help of AI_

---

*If this project helps you automate Veeam deployments, please give it a star on GitHub!*
