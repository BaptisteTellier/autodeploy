# Legacy mode: patched Veeam ISO

> ⚠️ **Legacy.** This folder documents the patched-ISO flow (`"LegacyISOPatch": true`). It still works and stays available for builds **older than Veeam 13.2.0.193**, and for the features the Veeam answer file cannot express. For Veeam 13.2.0.193 and later, use the default **seed ISO** mode described in the [main README](../README.md).

- Tested on build 13.0.0.4967_20250822 & 13.0.1.180_20251101 & 13.0.1.2067_20260310 & 13.1.0.411
- Folder content:
    - `production-config.json`, `static.json`, `vhr.json`, `viaproxy.json`, `viascsi.json`: sample configurations (run them with `-ConfigFile "legacy/<file>.json"` from the repository root)
    - [`powershell/`](powershell/): Hyper-V lab scripts (auto-deployment example)
    - [`packer/`](packer/): Packer remote kickstart example
    - `log/`: sample logs

## Features only available in legacy mode

- Modify ISO files (create custom copies or modify in place)
- Automated GRUB and Kickstart configuration injection (`GrubTimeout`, `CFGOnly`)
- Regional keyboard & timezone settings (`KeyboardLayout`, `Timezone`)
- Custom `/etc/hosts` entries (`HostsEntries`)
- (optional) node_exporter enablement (`NodeExporter`, `NodeExporterTLSEnabled`)
- (optional) Service Provider (VCSP) integration for v13.0.1+ (`VCSP*`)
- (optional) VBR tunning script, such as Syslog server addition (`SyslogServer`)
- (optional) Debug mode: enable root and ssh (`Debug`)

---

## Disclaimer : Before you edit your ISO
Installing additional Linux packages, third-party applications, or changing OS settings (other than those that can be controlled via the Veeam Host Management Console) on the Veeam Appliances is not supported. Veeam Customer Support cannot provide technical support for appliances with unsupported modifications due to their unpredictable impact on the appliance's security, stability, and performance.

https://www.veeam.com/kb4772

---

## Quick Start

> Add `"LegacyISOPatch": true` to the JSON. All samples in this folder (`production-config.json`, `static.json`, `viaproxy.json`, `viascsi.json`, `vhr.json`, `powershell/*.json`) already have it.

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
4. See [Powershell Folder](powershell/) for Auto-Deployment PowerShell Exemple :

- Create-ISO.ps1 - Generates multiple bootable ISO images for Veeam appliances ( VSA + VIA Proxy + VIA Hardened Repository )
- AutoProvisionning.ps1 - Add ISO to VMs, change boot order to DVD-ROM and starts Hyper-V VMs
- Install-VeeamInfra.ps1 - Configures Veeam infrastructure components (VIA Proxy + VIA Hardened Repository)

---

## Prerequisites

Same as the [main README](../README.md#prerequisites) (PowerShell 7+, `xorriso`), plus:
- **Memory**: Minimum 4GB RAM (8GB recommended for large ISOs)
- **Storage**: At least 14GB free space for ISO manipulation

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

## Configuration Parameters

> All keys below are **JSON config keys**. The only CLI argument is `-ConfigFile <path-to-json>`. Any key omitted from the JSON keeps its built-in default. A seed-only key (see the [main README](../README.md#seed-mode-parameters)) present in a legacy JSON makes the script fail.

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


### Security Notes (legacy mode)

- **IP Validation**: the script does **not** validate IPv4 format for `StaticIP`, `Subnet`, `Gateway` or `DNSServers`. Values are written to the kickstart `network` line as given. The only check is that `StaticIP`, `Subnet` and `Gateway` are non-blank when `UseDHCP=false`.
- **DNS Configuration**: Support for multiple DNS servers (joined with `,`)

### Input restrictions enforced by `Test-ParameterSafety`
Values are spliced into bash and xorriso arguments, so the script refuses (throws on) these characters:
- `VCSPUrl`, `VCSPLogin`, `VCSPPassword`: no `'` `"` `` ` `` `$`, CR or LF
- `SourceISO`, `OutputISO`, `LicenseFile`: no `'` `"` `` ` `` `$` `;` `&` `|` `<` `>`, CR or LF
- `HostsEntries` elements: no CR/LF, no control character or byte order mark, and no element equal to `EOF` (entries are trimmed; tabs become spaces). Both keys also work in seed mode since 2.11.
- `VeeamAdminPassword` is not restricted (it is written inside a quoted heredoc)
- Password complexity, Base32 MFA keys, the GUID recovery token format and the 15-character hostname limit are **not** checked by the script: the appliance enforces them at install time.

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
## Troubleshooting (legacy mode)

### Making ISO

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

