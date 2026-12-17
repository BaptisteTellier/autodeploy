#Requires -Version 7.0
<#
.SYNOPSIS
Veeam Appliance ISO Automation Tool

.LICENSE
MIT License - see LICENSE file for details

.AUTHOR
Baptiste TELLIER

.COPYRIGHT
Copyright (c) 2025 Baptiste TELLIER

.VERSION 2.12

.DESCRIPTION
Automates unattended installation and initial configuration of Veeam appliances
(VSA, VIA proxy, VIA iSCSI proxy, VIA hardened repository) from one JSON file.

TWO MODES (selected by the JSON key LegacyISOPatch):

1. Seed ISO (default, LegacyISOPatch false or absent) -- Veeam 13.2.0.193 or later.
   Builds a small cloud-init ISO (volume label "cidata") that is attached NEXT TO the
   untouched Veeam ISO. It contains the Veeam autoinstall file, user-data (the Host
   Management answer file), meta-data (hostname) and, for static IP, network-config.
   The vendor ISO is never opened. Output: <Hostname>_seed.iso (key SeedISO).
   Seed mode does NOT use the legacy defaults for secrets or network: VeeamAdminPassword
   and Hostname are required, absent secrets are left out, UseDHCP defaults to true.

2. Patched ISO (legacy, LegacyISOPatch = true) -- all builds.
   Rewrites the kickstart and GRUB inside a copy of the Veeam ISO. Needed for builds
   older than 13.2.0.193 and for features the answer file cannot express (keyboard,
   timezone, /etc/hosts, Debug, VCSP, Node Exporter, syslog).

A key that belongs to the other mode is rejected when present in the JSON.

Legacy mode is designed to run in the same directory as the source ISO file and creates customized copies without complex path handling.

Enhanced Features:
- APPLIANCE TYPE SELECTION: Support for VSA, VIA, VIAiscsi, and VIAHR appliances with dedicated deployment workflows
- JSON CONFIGURATION SUPPORT: Load all parameters from JSON configuration files for easy deployment management
- OUT-OF-PLACE ISO MODIFICATION: Creates customized copies without modifying the original ISO
- PATH HANDLING: Works ONLY in the current directory to keep paths portable across platforms
- Network Configuration: Supports both DHCP and static IP configurations with comprehensive validation
- Regional Settings: Configures keyboard layouts and timezone settings with proper validation
- Veeam Configuration Management: Implements Veeam auto deploy 
- Component Integration: Optional deployment of node_exporter monitoring and Veeam license automation
- Service Provider Integration: Automated VCSP connection and management agent installation - v13.0.1 required
- Enterprise Logging: Comprehensive logging system with timestamped Info/Warn/Error levels + output log file in current folder

The script uses xorriso for ISO manipulation. On macOS and Linux xorriso is called directly;
on Windows it is invoked through WSL, which is where xorriso lives on that platform.

official Veeam documentation:
  legacy : https://helpcenter.veeam.com/docs/vbr/userguide/deployment_linux_silent_deploy_install.html?ver=13
  seed   : https://helpcenter.veeam.com/docs/vbr/userguide/deployment_linux_silent_deploy_cloud_init.html?ver=13
  answers: https://helpcenter.veeam.com/docs/vbr/userguide/deployment_linux_silent_deploy_answer_file.html?ver=13

.PARAMETER ApplianceType
Specifies the type of Veeam appliance to customize. Valid values: "VSA", "VIA", "VIAiscsi", "VIAHR"
- VSA: Veeam Software appliance (default behavior)
- VIA: Veeam Infrastructure Appliance (JeOS - Proxy)
- VIAiscsi: Veeam Infrastructure Appliance (with iSCSI & NVMe/TCP) -- also sets applianceRole.iSCSI=true
- VIAHR: Veeam Hardened Repository (JeOS - Hardened Repository)
Default: "VSA"

.PARAMETER ConfigFile
Path to JSON configuration file. **MANDATORY** -- this is the ONLY CLI parameter accepted.
All other settings (ApplianceType, network, Veeam credentials, optional features, ...) MUST be defined in the JSON file.
Built-in defaults are applied first; any key present in the JSON overrides the corresponding default.
Example: "seed-vsa-dhcp.json" or "legacy/production-config.json"

.PARAMETER SourceISO
Specifies the filename of the source Veeam Software Appliance ISO file in the current directory.
Default: "VeeamSoftwareAppliance_13.0.0.4967_20250822.iso"

.PARAMETER OutputISO
Specifies the filename for the customized ISO output in the current directory. 
If empty, creates a file with "_customized" suffix.
Example: "veeam-prod.iso"

.PARAMETER InPlace
Switch parameter to modify the original ISO file directly instead of creating a new one.
When $false (default), creates a new customized ISO preserving the original.
Default: $false

.PARAMETER CreateBackup
Switch parameter to create a timestamped backup when using InPlace modification.
Only effective when InPlace is $true. Default: $true

.PARAMETER CleanupCFGFiles
Switch parameter to keep grub.cfg and vbr-ks.cfg for debug
Default: $true

.PARAMETER CFGOnly
Switch parameter to only create grub.cfg and vbr-ks.cfg for debug
Default: $false

.PARAMETER GrubTimeout
Sets the GRUB bootloader timeout value in seconds. Default: 10

.PARAMETER KeyboardLayout
Keyboard layout code (e.g., 'us', 'fr', 'de', 'uk'). Default: "fr"

.PARAMETER Timezone
System timezone, an IANA name (e.g., 'Europe/Paris', 'America/New_York', 'UTC').
Legacy mode default: "Europe/Paris". Seed mode (2.11+, experimental): optional, empty by
default; when set, written as the cloud-init timezone key.

.PARAMETER Hostname
Hostname for the deployed Veeam appliance. Default: "veeam-server"

.PARAMETER UseDHCP
Switch parameter to configure network interface for DHCP. When set, static IP parameters are ignored.
Default: $false

.PARAMETER StaticIP
IP address for static network configuration. Required when UseDHCP is $false.
Must be a valid IPv4 address format. Example: "192.168.1.100"

.PARAMETER Subnet
Subnet mask for static network configuration. Required when UseDHCP is $false.
Must be a valid IPv4 subnet mask format. Example: "255.255.255.0"

.PARAMETER Gateway
Gateway IP address for static network configuration. Required when UseDHCP is $false.
Must be a valid IPv4 address format. Example: "192.168.1.1"

.PARAMETER DNSServers
Array of DNS server IP addresses for static network configuration.
Default: @("192.168.1.64", "8.8.4.4")

.PARAMETER EnableIPv6
CURRENTLY INERT -- setting this to $false does NOT disable IPv6.
The implementation is commented out in Set-NetworkConfiguration: the generated
kickstart looked correct (`--noipv6` plus `ipv6.disable=1` on the kernel command
line) but the booted appliance still came up with IPv6 active, so the option only
claimed to work. The key is still accepted so existing JSON configs do not raise an
unknown-key warning, and a warning is logged when it is set to $false.
Re-enabling is a matter of uncommenting the two blocks. Not a priority.
JSON note: must be a real boolean (`true` / `false`), not a string.
Default: $true

##### Veeam Security Configuration #####

.PARAMETER VeeamAdminPassword
Password for the Veeam Backup & Replication administrator account.
Must meet enterprise security complexity requirements: minimum 15 characters with uppercase, lowercase, numbers, and special characters.
This account provides full administrative access to the Veeam console and all backup operations.
Default: "123q123Q123!123"

.PARAMETER VeeamAdminMfaSecretKey
Base32-encoded secret key for multi-factor authentication (MFA) for the admin account.
Used for TOTP (Time-based One-Time Password) authentication with apps like Google Authenticator or Microsoft Authenticator.
Must be a valid Base32 string (A-Z, 2-7, no padding) between 16-32 characters.
Default: "JBSWY3DPEHPK3PXP"

.PARAMETER VeeamAdminIsMfaEnabled
Enable or disable multi-factor authentication for the administrator account.
Recommended setting is "true" for enhanced security in production environments.
When enabled, users must provide both password and TOTP code for console access.
Default: "true"

.PARAMETER VeeamSoPassword
Password for the Veeam Security Officer (SO) account.
The SO account provides service-level access separate from administrative functions for improved security separation.
Must meet the same complexity requirements as the admin password.
Default: "123w123W123!123"

.PARAMETER VeeamSoMfaSecretKey
Base32-encoded MFA secret key for the Security Officer account.
Follows the same format requirements as the admin MFA key.
Should be different from the admin account's MFA key for security isolation.
Used for TOTP authentication when SO account access is required.
Default: "JBSWY3DPEHPK3PXP"

.PARAMETER VeeamSoIsMfaEnabled
Enable or disable multi-factor authentication for the Security Officer account.
Recommended setting is "true" for production environments to secure service-level access.
When enabled, automated systems must provide TOTP codes for SO account operations.
Default: "true"

.PARAMETER VeeamSoRecoveryToken
GUID-format recovery token for Security Officer account emergency access.
Used for account recovery scenarios when MFA devices are unavailable or lost.
Must follow standard GUID format: 8-4-4-4-12 hexadecimal digits (xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx).
Store this token securely in your organization's password management system.
Default: "eb9fcbf4-2be6-e94d-4203-dded67c5a450"

.PARAMETER VeeamSoIsEnabled
Enable or disable the Security Officer account entirely.
When set to "true", creates and configures the SO account with specified security settings.
When set to "false", only the administrator account is configured.
Recommended setting is "true" for enterprise deployments requiring role separation.
Default: "true"

.PARAMETER NtpServer
Network Time Protocol (NTP) server(s) for system time synchronization.
Accepts EITHER a single string OR an array of strings (FQDN or IP address).
- Single server (string form, backward-compatible): "time.nist.gov"
- Multiple servers (array form):                  ["ntp1.example.local", "ntp2.example.local"]
When multiple servers are provided, they are rendered as `ntp.servers=ntp1;ntp2;...` (semicolon-separated)
in /etc/veeam/vbr_init.cfg, matching the Veeam host manager format.
Proper time synchronization is critical for Veeam operations, backup scheduling, and certificate validation.
Recommended to use your organization's internal NTP servers or reliable public pools.
Default: @("time.nist.gov")

.PARAMETER ExternalManagersInstallationEnabled
VSA 13.1+ Host Manager flag: allow installation of external managers on the appliance.
Rendered into /etc/veeam/vbr_init.cfg as `externalManagersInstallation.enabled=true|false`.
Default: $false

.PARAMETER ExternalManagersInstallationTimeout
VSA 13.1+ Host Manager flag: timeout (in seconds) for the external managers installation window.
After the timeout expires, Veeam Host Manager automatically disables the option.
Always emitted to /etc/veeam/vbr_init.cfg as `externalManagersInstallation.timeout=<seconds>`.
Default: 1800 (30 minutes, Veeam's default). Maximum: 604800 (seed mode check).

.PARAMETER HighAvailabilityEnabled
VSA 13.1+ Host Manager flag: enable high availability mode on the appliance.
Rendered into /etc/veeam/vbr_init.cfg as `highAvailability.enabled=true|false`.
Default: $false

.PARAMETER HighAvailabilityTimeout
VSA 13.1+ Host Manager flag: timeout (in seconds) for the high availability initialization window.
After the timeout expires, Veeam Host Manager automatically disables the option.
Always emitted to /etc/veeam/vbr_init.cfg as `highAvailability.timeout=<seconds>`.
Default: 28800 (8 hours, Veeam's default)

.PARAMETER NodeExporter
Boolean flag to enable node_exporter deployment.
Default: $false

.PARAMETER NodeExporterTLSEnabled
Enable TLS on the node_exporter metrics endpoint (HTTPS instead of HTTP).
When $true, runs `Set-VBRNodeExporterOptions -EnableMetricsSharing -EnableTLS`
so the /metrics endpoint switches from http://<VSA>/metrics to https://<VSA>/metrics.
Only effective when NodeExporter=$true. VSA-only.
Default: $false

.PARAMETER LicenseVBRTune
Boolean flag to enable automatic Veeam license installation. Default: $false

.PARAMETER SyslogServer
Syslog server IP address.
Default: ""

.PARAMETER VCSPConnection
Boolean flag to enable VCSP connection. 
Default: $false

.PARAMETER Debug
Enable debug mode for SSH access during installation. When enabled:
- Keeps SSH service enabled  
- Sets root password to plaintext (123q123Q123!123)
- Enables root SSH login
- Opens SSH port (22) in firewall temporarily
WARNING: Only use in test/development environments. Do not use in production.
Default: $false

.PARAMETER VIASingleDisk
VIA-only flag (applies to ApplianceType=VIA, VIAiscsi, VIAHR -- throws on VSA).
When $true, the script selects the source ISO's existing "Single-Disk Deployment"
GRUB menu entry as the boot default, instead of the standard
"Standard (Multi-Disk) Deployment" label shared by all three VIA workflows.
The script does NOT add any kernel flag itself -- it relies on that pre-existing menu
entry (which already passes `inst.vsingledisk`, wiping all devices).
Requires the source VIA ISO to ship the "Single-Disk Deployment" GRUB menu entry.
Seed mode: written as is_singledisk in veeam-proxy-autoinstall.json.
Default: $false

##### Mode switch and seed-only keys (v2.10) #####

.PARAMETER LegacyISOPatch
false (default): build a cloud-init seed ISO. true: patch the Veeam ISO (legacy flow).
JSON boolean or the exact string "true"/"false". Default: $false

.PARAMETER SeedISO
Seed mode. Output file name in the working directory (no folder). Must not exist yet.
Default: "<Hostname>_seed.iso"

.PARAMETER InstallMode
Seed mode. "install" (wipe all disks and install), "reinstall" (reinstall the OS, keep
the data disk; the machine must already run the same appliance) or "none" (no
autoinstall file: configuration only, for OVA / Hyper-V template deployments).
Default: "install"

.PARAMETER MacAddress
Seed mode. MAC address of the adapter that gets the static IP (network-config matches
adapters by MAC). When UseDHCP is false, set exactly one of MacAddress or InterfaceName.
Example: "00:50:56:00:00:01"

.PARAMETER InterfaceName
Seed mode, experimental. Linux name of the adapter that gets the static IP, for when the
MAC address is unknown (Hyper-V: eth0, VMware vmxnet3: ens192 or ens160). Outside Veeam's
documented network-config format: if the console shows a DHCP address, use MacAddress.

.PARAMETER NtpStrict
Seed mode. false = continue the initial configuration if NTP setup or sync fails.
Default: $true

.PARAMETER VeeamAdminIsTempPassword
Seed mode. true = veeamadmin must change the password at first login (no MFA key allowed).
Default: $false

.PARAMETER VeeamSoIsTempPassword
Seed mode. Same as VeeamAdminIsTempPassword for veeamso. Default: $false

.PARAMETER DomainAddress
Seed mode, VSA only. Domain name or domain controller FQDN to join. Requires exactly one
of DomainOneTimePassword or DomainKerberosTicketBase64 (no account credentials), and a
Hostname of 15 characters or fewer.

.PARAMETER DomainOneTimePassword
Seed mode. One-time password of the pre-staged computer account.

.PARAMETER DomainKerberosTicketBase64
Seed mode. Base64-encoded MIT Kerberos credentials cache.

.PARAMETER DomainComputerOU
Seed mode. Organizational unit for the computer account (optional).

.PARAMETER Users
Seed mode. Additional accounts, as an array in Veeam's native users[] format
(name, password, role, description, isTempPassword, isMfaEnabled, mfaSecretKey,
vbrRoles, apiKeys[]). Structural rules are checked by the script;
API key formats, scopes and vbrRoles values are checked by the appliance.
Seed mode writes every account password (veeamadmin, veeamso, Users) as a SHA-512
crypt hash: write cleartext passwords in the JSON, never hashes.
Default: @()

.EXAMPLE
Run the script (JSON-only mode -- this is the only supported invocation):
.\autodeploy.ps1 -ConfigFile "legacy/production-config.json"

.NOTES
File Name      : autodeploy.ps1
Author         : Baptiste TELLIER
Prerequisite   : PowerShell 7+ and xorriso (via WSL on Windows; native on macOS/Linux)
Version        : 2.12
Creation Date  : 24/09/2025
Last Modified  : 17/12/2026

REQUIREMENTS:
- xorriso:
    Windows      : WSL with the xorriso package installed
    macOS        : brew update && brew install xorriso
    Ubuntu/Debian: sudo apt-get update && sudo apt-get install -y xorriso
    RHEL/Rocky   : sudo dnf install -y xorriso
- Legacy mode: source ISO file must be in the same directory as this script
- Seed mode: no ISO needed; Veeam 13.2.0.193 or later on the appliance side
- Optional: JSON configuration file for simplified parameter management
- Optional: 'license' folder with .lic files for license automation
- Optional: 'node_exporter' folder with binaries for monitoring deployment

USAGE:
- Place this script in the same directory as your ISO file
- Create a JSON configuration file with your desired settings (ApplianceType included)
- Run the script with -ConfigFile (the ONLY accepted CLI parameter)
- All operations happen in the current directory

JSON CONFIGURATION:
The script is JSON-only. All parameters MUST come from the JSON config file (CLI overrides are no longer supported).
Built-in defaults apply for any key omitted from the JSON. See example JSON file for the full schema.

OUTPUT:
- Seed mode: <Hostname>_seed.iso (cidata) -- contains cleartext secrets, delete after use
- Legacy mode: Customized ISO
- grub.cfg (optional)
- vbr-ks.cfg (optional)
- ISO_Customization.log

SECURITY NOTE:
- The generated kickstart (vbr-ks.cfg / proxy-ks.cfg) necessarily contains all Veeam
  passwords, MFA secret keys and recovery tokens in cleartext. With CleanupCFGFiles=$true
  (default) it is deleted after the ISO is built, but it persists when CFGOnly=$true or
  CleanupCFGFiles=$false. Treat these .cfg files -- and the produced ISO -- as secret
  material and store/shred them accordingly. The ISO_Customization log does not record
  credentials (only ISO/xorriso commands are logged).

#>

#region Parameters
# JSON-ONLY MODE: all settings are loaded from the JSON config file.
# The only CLI parameter accepted is -ConfigFile (path to the JSON).
# Defaults are applied first by Set-DefaultParameter, then overridden by JSON.
param (
    [Parameter(Mandatory = $true, HelpMessage = "Path to the JSON configuration file containing all script settings.")]
    [string]$ConfigFile
)
#endregion

#region Logging Functions

function Write-Log {
    param(
        [string]$Message,
        [ValidateSet('Info','Warn','Error')][string]$Level = 'Info'
    )
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    switch ($Level) {
        'Info'  { Write-Host "[$timestamp][INFO] $Message" -ForegroundColor Cyan }
        'Warn'  { Write-Warning "[$timestamp][WARN] $Message" }
        'Error' { Write-Host "[$timestamp][ERROR] $Message" -ForegroundColor Red }
    }
}

#endregion

#region JSON Configuration Functions

function Import-JSONConfig {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ConfigFilePath
    )
    
    try {
        if (-not (Test-Path $ConfigFilePath)) {
            throw "Configuration file not found: $ConfigFilePath"
        }
        
        Write-Log "Loading configuration from: $ConfigFilePath" 'Info'
        $jsonContent = Get-Content $ConfigFilePath -Raw -ErrorAction Stop
        $config = $jsonContent | ConvertFrom-Json -ErrorAction Stop
        
        Write-Log "JSON configuration loaded successfully" 'Info'
        return $config
    }
    catch {
        Write-Log "Failed to load JSON configuration: $($_.Exception.Message)" 'Error'
        throw "JSON configuration error: $($_.Exception.Message)"
    }
}

# WHY: every setting the script reads from script-scope, with the deployment mode it
# belongs to. Single source of truth: $script:KnownParameters is derived from it, so a
# key cannot be added without a class.
#   Common -- used by both modes
#   Legacy -- only the patched-ISO flow (LegacyISOPatch = true)
#   Seed   -- only the cloud-init seed ISO flow (default)
# A key of the other mode present in the JSON is an error (Test-ModeKeys), whatever its value.
$script:KeyClass = [ordered]@{
    ApplianceType                       = 'Common'
    Hostname                            = 'Common'
    UseDHCP                             = 'Common'
    StaticIP                            = 'Common'
    Subnet                              = 'Common'
    Gateway                             = 'Common'
    DNSServers                          = 'Common'
    VeeamAdminPassword                  = 'Common'
    VeeamAdminMfaSecretKey              = 'Common'
    VeeamAdminIsMfaEnabled              = 'Common'
    VeeamSoPassword                     = 'Common'
    VeeamSoMfaSecretKey                 = 'Common'
    VeeamSoIsMfaEnabled                 = 'Common'
    VeeamSoRecoveryToken                = 'Common'
    VeeamSoIsEnabled                    = 'Common'
    NtpServer                           = 'Common'
    NtpRunSync                          = 'Common'
    ExternalManagersInstallationEnabled = 'Common'
    ExternalManagersInstallationTimeout = 'Common'
    HighAvailabilityEnabled             = 'Common'
    HighAvailabilityTimeout             = 'Common'
    LicenseVBRTune                      = 'Common'
    LicenseFile                         = 'Common'
    VIASingleDisk                       = 'Common'
    LegacyISOPatch                      = 'Common'
    Timezone                            = 'Common'
    HostsEntries                        = 'Common'

    SourceISO                           = 'Legacy'
    OutputISO                           = 'Legacy'
    InPlace                             = 'Legacy'
    CreateBackup                        = 'Legacy'
    CleanupCFGFiles                     = 'Legacy'
    CFGOnly                             = 'Legacy'
    GrubTimeout                         = 'Legacy'
    KeyboardLayout                      = 'Legacy'
    Debug                               = 'Legacy'
    NodeExporter                        = 'Legacy'
    NodeExporterTLSEnabled              = 'Legacy'
    SyslogServer                        = 'Legacy'
    VCSPConnection                      = 'Legacy'
    VCSPUrl                             = 'Legacy'
    VCSPLogin                           = 'Legacy'
    VCSPPassword                        = 'Legacy'
    EnableIPv6                          = 'Legacy'

    SeedISO                             = 'Seed'
    InstallMode                         = 'Seed'
    MacAddress                          = 'Seed'
    InterfaceName                       = 'Seed'
    NtpStrict                           = 'Seed'
    VeeamAdminIsTempPassword            = 'Seed'
    VeeamSoIsTempPassword               = 'Seed'
    DomainAddress                       = 'Seed'
    DomainOneTimePassword               = 'Seed'
    DomainKerberosTicketBase64          = 'Seed'
    DomainComputerOU                    = 'Seed'
    Users                               = 'Seed'
}
$script:KnownParameters = @($script:KeyClass.Keys)

function Set-DefaultParameter {
    # JSON-ONLY MODE: defaults are applied first, then JSON values override per-key.
    # Any key omitted from the JSON keeps its default value below.
    $defaults = [ordered]@{
        ApplianceType            = "VSA"
        SourceISO                = "VeeamSoftwareAppliance_13.0.0.4967_20250822.iso"
        OutputISO                = ""
        InPlace                  = $false
        CreateBackup             = $true
        CleanupCFGFiles          = $true
        CFGOnly                  = $false
        GrubTimeout              = 10
        KeyboardLayout           = "fr"
        Timezone                 = "Europe/Paris"
        Hostname                 = "veeam-server"
        UseDHCP                  = $false
        StaticIP                 = "192.168.1.166"
        Subnet                   = "255.255.255.0"
        Gateway                  = "192.168.1.1"
        DNSServers               = @("192.168.1.64", "8.8.4.4")
        EnableIPv6               = $true
        VeeamAdminPassword       = "123q123Q123!123"
        VeeamAdminMfaSecretKey   = "JBSWY3DPEHPK3PXP"
        VeeamAdminIsMfaEnabled   = "true"
        VeeamSoPassword          = "123w123W123!123"
        VeeamSoMfaSecretKey      = "JBSWY3DPEHPK3PXP"
        VeeamSoIsMfaEnabled      = "true"
        VeeamSoRecoveryToken     = "eb9fcbf4-2be6-e94d-4203-dded67c5a450"
        VeeamSoIsEnabled         = "true"
        NtpServer                = @("time.nist.gov")
        NtpRunSync               = "true"
        ExternalManagersInstallationEnabled = $false
        ExternalManagersInstallationTimeout = 1800    # Veeam default (30 min); after timeout, Veeam auto-disables the option
        HighAvailabilityEnabled             = $false
        HighAvailabilityTimeout             = 28800   # Veeam default (8 h); after timeout, Veeam auto-disables the option
        NodeExporter             = $false
        NodeExporterTLSEnabled   = $false
        LicenseVBRTune           = $false
        LicenseFile              = "Veeam-100instances-entplus-monitoring-nfr.lic"
        SyslogServer             = ""
        VCSPConnection           = $false
        VCSPUrl                  = ""
        VCSPLogin                = ""
        VCSPPassword             = ""
        Debug                    = $false
        VIASingleDisk            = $false
        # Extra lines appended to /etc/hosts on the appliance, in Linux hosts-file
        # syntax ("<ip> <name> [alias...]"). Empty = the file is left untouched.
        HostsEntries             = @()

        # Mode switch: false (default) = cloud-init seed ISO, true = patch the vendor ISO.
        LegacyISOPatch           = $false

        # Seed-only keys. Set-SeedModeDefault replaces the defaults of absent keys in
        # seed mode; the values here only exist so every known key has a variable.
        SeedISO                     = ""
        InstallMode                 = "install"
        MacAddress                  = ""
        InterfaceName               = ""
        NtpStrict                   = $true
        VeeamAdminIsTempPassword    = $false
        VeeamSoIsTempPassword       = $false
        DomainAddress               = ""
        DomainOneTimePassword       = ""
        DomainKerberosTicketBase64  = ""
        DomainComputerOU            = ""
        Users                       = @()
    }
    foreach ($name in $defaults.Keys) {
        Set-Variable -Name $name -Value $defaults[$name] -Scope Script
    }
    Write-Log "Default parameters initialized ($($defaults.Count) keys)" 'Info'
}

function Update-ParametersFromJSON {
    param(
        [Parameter(Mandatory = $true)]
        [PSCustomObject]$Config
    )

    Write-Log "Applying JSON configuration..." 'Info'

    # JSON is the single source of truth. Any key present in the JSON overrides the default.
    $parametersUpdated = 0
    foreach ($name in $script:KnownParameters) {
        if ($Config.PSObject.Properties[$name]) {
            Set-Variable -Name $name -Value $Config.$name -Scope Script
            $parametersUpdated++
        }
    }

    # Removed in 2.10: configuration restore. Fail instead of silently deploying without
    # the restore the user asked for. RestoreConfig=false is harmless and only warns below.
    if ($Config.PSObject.Properties['RestoreConfig'] -and $Config.RestoreConfig) {
        throw "RestoreConfig was removed in version 2.10 (configuration restore is no longer supported). Set it to false or remove it from the JSON, then restore the configuration manually after deployment."
    }

    # Warn about unknown keys in the JSON (typos, deprecated settings, ...).
    $unknown = $Config.PSObject.Properties.Name | Where-Object { $_ -notin $script:KnownParameters }
    if ($unknown) {
        Write-Log "JSON contains unknown keys (ignored): $($unknown -join ', ')" 'Warn'
    }

    # Backward-compat: NtpServer accepts either a string ("a") or an array (["a","b","c"]).
    # Normalize to array form so Get-VeeamHostConfigBlock can always use $NtpServer -join ';'.
    if ($script:NtpServer -isnot [array]) { $script:NtpServer = @($script:NtpServer) }

    # Same treatment for HostsEntries: a single entry may be given as a bare string
    # ("10.0.0.10 vbr01") instead of a one-element array.
    if ($null -eq $script:HostsEntries) {
        $script:HostsEntries = @()
    } elseif ($script:HostsEntries -isnot [array]) {
        $script:HostsEntries = @($script:HostsEntries)
    }

    Write-Log "Applied $parametersUpdated parameters from JSON configuration" 'Info'
}

function ConvertTo-StrictBoolean {
    # The legacy samples and defaults store some booleans as the strings "true"/"false",
    # and [bool]"false" is $true in PowerShell. This accepts a real boolean or exactly
    # the lower-case strings "true"/"false", and rejects anything else by key name.
    param(
        [Parameter(Mandatory)][string]$Name,
        [AllowNull()]$Value
    )
    if ($Value -is [bool]) { return $Value }
    if ($Value -is [string]) {
        if ($Value -ceq 'true')  { return $true }
        if ($Value -ceq 'false') { return $false }
    }
    throw "$Name must be true or false (JSON boolean or the string `"true`"/`"false`")."
}

function Test-ModeKeys {
    # Presence, not value, decides: a key of the other mode in the JSON fails even when
    # it is false or empty, so a v2.9 file never switches mode without a message.
    param([Parameter(Mandatory)][PSCustomObject]$Config)

    $otherClass = if ($script:LegacyISOPatch -eq $true) { 'Seed' } else { 'Legacy' }
    $offending = @($Config.PSObject.Properties.Name | Where-Object {
        $script:KeyClass.Contains($_) -and $script:KeyClass[$_] -eq $otherClass
    })
    if ($offending.Count -eq 0) { return }

    $list = $offending -join ', '
    if ($otherClass -eq 'Legacy') {
        throw "Seed mode (LegacyISOPatch false or absent) does not accept: $list. Set `"LegacyISOPatch`": true to keep the patched-ISO flow, or remove these keys."
    }
    throw "LegacyISOPatch is true, so these seed-only keys are not accepted: $list. Remove them or set LegacyISOPatch to false."
}

function Test-ParameterSafety {
    # A handful of JSON values are interpolated into the GENERATED kickstart's nested
    # shell / PowerShell command contexts. Characters that close those quote contexts --
    # or trigger expansion when the kickstart runs as root on the appliance -- would
    # corrupt the generated script or change what executes. Reject them early with a
    # clear message, rather than trying to escape through 2-3 nested quoting layers.
    #
    # NOTE: the main credential block (vbr_init.cfg) uses a quoted 'EOF' heredoc, so
    # passwords there are fully literal and may contain $, !, etc. We therefore only
    # constrain the values that still land in quoted command arguments below.

    $q = "'"; $dq = '"'; $bt = '`'; $dl = '$'; $nl = "`r`n"

    $checks = @(
        # Interpolated into pwsh -Command '... "<value>" ...' in the VCSP block: the bash
        # single quote ('), the PowerShell string quote ("), the PowerShell escape (`)
        # and $ (PS expansion at appliance runtime) all break or alter the command.
        @{ Names = @('VCSPUrl', 'VCSPLogin', 'VCSPPassword')
           Forbidden = [char[]]($q + $dq + $bt + $dl + $nl)
           Context = "a PowerShell command argument" }

        # Used as filenames in xorriso (cmd /c) and bash cp/chmod commands.
        @{ Names = @('SourceISO', 'OutputISO', 'LicenseFile', 'SeedISO')
           Forbidden = [char[]]($q + $dq + $bt + $dl + ';&|<>' + $nl)
           Context = "a filename in a shell command" }
    )

    foreach ($check in $checks) {
        foreach ($name in $check.Names) {
            $val = Get-Variable -Name $name -Scope Script -ValueOnly -ErrorAction SilentlyContinue
            if ([string]::IsNullOrEmpty($val)) { continue }   # empty/optional values are fine
            if (([string]$val).IndexOfAny($check.Forbidden) -ge 0) {
                throw "Parameter '$name' contains a disallowed character. Its value is interpolated into $($check.Context) in the generated kickstart, where a quote, backtick, dollar sign or control character would break or alter the command. Please remove such characters."
            }
        }
    }

    # HostsEntries is an array, so it is checked separately from the scalar table above.
    # Legacy mode writes each entry verbatim inside a quoted-'EOF' heredoc of the
    # kickstart; seed mode writes it inside a YAML literal block of the cloud-init
    # user-data. In both, $, backticks, quotes and ! are literal. What can escape:
    #   * an embedded CR/LF, which splits one entry into several lines
    #   * an entry equal to EOF, which closes the kickstart heredoc early
    #   * a BOM or another control character, which makes the YAML unparseable
    #     (cloud-init would then drop the whole user-data, Veeam answer file included)
    #   * U+0085, U+2028 or U+2029: line breaks for the YAML 1.1 parser of cloud-init,
    #     so they would end the write_files block and inject cloud-config keys
    #     (runcmd, users...). C1 controls and Unicode format characters go with them.
    # Entries are trimmed (leading spaces would change the YAML block indentation)
    # and tabs become spaces.
    $clean = [System.Collections.Generic.List[string]]::new()
    $tabsReplaced = $false
    foreach ($entry in $script:HostsEntries) {
        $line = [string]$entry
        if ($line.IndexOfAny([char[]]"`r`n") -ge 0) {
            throw "HostsEntries contains an entry with an embedded line break: '$line'. Each array element must be a single /etc/hosts line -- split it into separate elements."
        }
        if ($line.Contains("`t")) {
            $line = $line.Replace("`t", ' ')
            $tabsReplaced = $true
        }
        $line = $line.Trim()
        if ($line -eq 'EOF') {
            throw "HostsEntries contains an entry equal to 'EOF'. Legacy mode writes /etc/hosts through an EOF heredoc in the kickstart, so it would truncate the block. Remove that entry."
        }
        foreach ($ch in $line.ToCharArray()) {
            $cat = [char]::GetUnicodeCategory($ch)
            if ([int]$ch -lt 0x20 -or [int]$ch -eq 0x7F -or [int]$ch -eq 0xFEFF -or
                ([int]$ch -ge 0x80 -and [int]$ch -le 0x9F) -or [int]$ch -eq 0x2028 -or [int]$ch -eq 0x2029 -or
                $cat -eq [System.Globalization.UnicodeCategory]::Format -or
                $cat -eq [System.Globalization.UnicodeCategory]::Control -or
                $cat -eq [System.Globalization.UnicodeCategory]::LineSeparator -or
                $cat -eq [System.Globalization.UnicodeCategory]::ParagraphSeparator) {
                throw ("HostsEntries entry {0} contains a control character or a byte order mark (U+{1:X4}). Each entry must be plain text: '<ip> <name> [alias...]'." -f ($clean.Count + 1), [int]$ch)
            }
        }
        $clean.Add($line)
    }
    if ($tabsReplaced) { Write-Log "HostsEntries: tabs replaced by spaces." 'Info' }
    $script:HostsEntries = [string[]]$clean.ToArray()

    Write-Log "Parameter safety validation passed" 'Info'
}

function Test-TimezoneShape {
    # IANA name shape (Europe/Paris, America/Argentina/Buenos_Aires, Etc/GMT+1, UTC).
    # Shape only: [TimeZoneInfo] would accept Windows names on a Windows build host and
    # reads the build host's zone data, not the appliance's. Seed mode fails on a bad
    # value (cloud-init's timezone module would fail on the appliance); legacy mode
    # only warns, so JSON files that worked before keep working.
    param([AllowEmptyString()][string]$Value, [switch]$Strict)
    if ([string]::IsNullOrEmpty($Value)) { return }
    if ($Value -cmatch '\A(UTC|[A-Za-z][A-Za-z0-9_+\-]*(/[A-Za-z0-9_+\-]+){1,2})\z' -and $Value -notmatch '\.\.') { return }
    $msg = "Timezone '$Value' is not an IANA time zone name such as 'Europe/Paris', 'America/New_York' or 'UTC' (Windows names such as 'Romance Standard Time' are not accepted)."
    if ($Strict) { throw $msg }
    Write-Log "$msg Writing it anyway." 'Warn'
}

function Test-HostsEntryShape {
    # Advisory only. /etc/hosts accepts more than is worth encoding as a grammar
    # (comments, tabs, IPv6, arbitrary alias counts), so a malformed-looking entry
    # is logged and kept rather than rejected -- the appliance simply ignores lines
    # it cannot parse, and a hard error here would block legitimate exotic entries.
    foreach ($entry in $script:HostsEntries) {
        $line = ([string]$entry).Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) { continue }

        $first = ($line -split '\s+')[0]
        $parsed = [ipaddress]::None
        if (-not [ipaddress]::TryParse($first, [ref]$parsed)) {
            Write-Log "HostsEntries: '$line' does not start with an IP address -- /etc/hosts expects '<ip> <name> [alias...]'. Writing it anyway." 'Warn'
        } elseif (($line -split '\s+').Count -lt 2) {
            Write-Log "HostsEntries: '$line' has an IP but no hostname -- the appliance will ignore this line. Writing it anyway." 'Warn'
        }
    }
}

#endregion

#region Helper Functions

function Get-XorrisoInstallHint {
    <#
    .SYNOPSIS
        Returns a runnable command that installs xorriso on this platform.
    .DESCRIPTION
        Reads ID and ID_LIKE from /etc/os-release. ID_LIKE is what maps
        derivatives onto their parent's package manager - Rocky/Alma/CentOS
        to dnf, Mint/Pop to apt-get - without enumerating every distro.

        Returns the command as text. The caller prints it; the script never
        runs a package manager itself.
    #>
    param(
        [string]$OsReleasePath = '/etc/os-release',
        [bool]$MacOSPlatform = $IsMacOS
    )

    $generic = "xorriso not found on PATH. Install it with your distribution's package manager."

    if ($MacOSPlatform) {
        return 'brew update && brew install xorriso'
    }

    if (-not (Test-Path $OsReleasePath)) {
        return $generic
    }

    # Match ID= and ID_LIKE=, tolerating optional surrounding quotes.
    $osRelease = Get-Content $OsReleasePath -Raw
    $id     = if ($osRelease -match '(?m)^ID="?([^"\r\n]*)"?')      { $Matches[1] } else { '' }
    $idLike = if ($osRelease -match '(?m)^ID_LIKE="?([^"\r\n]*)"?') { $Matches[1] } else { '' }
    $family = "$id $idLike"

    if ($family -match '(?i)\b(debian|ubuntu)\b') {
        return 'sudo apt-get update && sudo apt-get install -y xorriso'
    }
    if ($family -match '(?i)\b(rhel|fedora|centos)\b') {
        return 'sudo dnf install -y xorriso'
    }

    return $generic
}

function Test-Prerequisites {
    # -Seed: seed mode never opens the vendor ISO, so SourceISO is not checked.
    param([switch]$Seed)

    Write-Log "Testing prerequisites..." 'Info'

    if ($IsWindows) {
        # Windows has no native xorriso - it runs inside WSL.
        try {
            $wslTest = & wsl echo "test" 2>$null
            if ($wslTest -ne "test") {
                throw "WSL is not available or not responding correctly"
            }
            Write-Log "WSL is available" 'Info'
        }
        catch {
            Write-Log "WSL test failed: $($_.Exception.Message)" 'Error'
            return $false
        }

        try {
            $xorrisoTest = & wsl which xorriso 2>$null
            if ([string]::IsNullOrWhiteSpace($xorrisoTest)) {
                throw "xorriso not found. Install with: wsl sudo apt-get install xorriso"
            }
            Write-Log "xorriso is available at: $xorrisoTest" 'Info'
        }
        catch {
            Write-Log "xorriso test failed: $($_.Exception.Message)" 'Error'
            Write-Log "Please install xorriso: wsl sudo apt-get update && wsl sudo apt-get install xorriso" 'Error'
            return $false
        }
    }
    else {
        # macOS and Linux call xorriso directly.
        $xorrisoCmd = Get-Command xorriso -ErrorAction SilentlyContinue
        if (-not $xorrisoCmd) {
            Write-Log "xorriso not found on PATH" 'Error'
            Write-Log "Install it with: $(Get-XorrisoInstallHint)" 'Error'
            return $false
        }
        Write-Log "xorriso is available at: $($xorrisoCmd.Source)" 'Info'
    }

    if (-not $Seed -and -not (Test-Path $SourceISO)) {
        Write-Log "Source ISO not found in current directory: $SourceISO" 'Error'
        Write-Log "Please ensure the ISO file is in the same directory as this script" 'Error'
        return $false
    }

    Write-Log "All prerequisites validated successfully" 'Info'
    return $true
}

function Initialize-ISOOperation {
    $currentDir = Get-Location
    Write-Log "Working in directory: $currentDir" 'Info'

    if ($InPlace) {
        $targetISO = $SourceISO
        Write-Log "In-place modification mode: will modify $SourceISO directly" 'Info'

        if ($CreateBackup) {
            $sourceBaseName = [System.IO.Path]::GetFileNameWithoutExtension($SourceISO)
            $sourceExtension = [System.IO.Path]::GetExtension($SourceISO)
            $backupName = "$sourceBaseName`_backup_$(Get-Date -Format 'yyyyMMdd_HHmmss')$sourceExtension"

            Write-Log "Creating backup: $backupName" 'Info'
            Copy-Item $SourceISO $backupName -Force
            Write-Log "Backup created successfully" 'Info'
            $backupPath = $backupName
        } else {
            $backupPath = $null
        }
    }
    else {
        if ([string]::IsNullOrWhiteSpace($OutputISO)) {
            $sourceBaseName = [System.IO.Path]::GetFileNameWithoutExtension($SourceISO)
            $sourceExtension = [System.IO.Path]::GetExtension($SourceISO)
            $targetISO = "$sourceBaseName`_customized$sourceExtension"
        } else {
            $targetISO = $OutputISO
        }

        Write-Log "Out-of-place modification mode: creating $targetISO" 'Info'
        Copy-Item $SourceISO $targetISO -Force
        Write-Log "Working copy created: $targetISO" 'Info'
        $backupPath = $null
    }

    return @{
        SourceISO = $SourceISO
        TargetISO = $targetISO
        BackupPath = $backupPath
        IsInPlace = [bool]$InPlace
        Mode = if ($CFGOnly) {"CFG ONLY"} elseif ($InPlace) { "In-Place" } else { "Out-of-Place" }
        Debug = $Debug
    }
}

function Resolve-XorrisoInvoker {
    <#
    .SYNOPSIS
        Determines how to launch xorriso on the current platform.
    .DESCRIPTION
        Windows has no native xorriso, so it is invoked through WSL. macOS and
        Linux call the binary directly. Called once at startup; every xorriso
        call then goes through Invoke-Xorriso without knowing the platform.

        WindowsPlatform is a parameter rather than a direct $IsWindows read so
        both branches can be tested - $IsWindows is read-only and cannot be
        mocked.
    #>
    param(
        [bool]$WindowsPlatform = $IsWindows
    )

    if ($WindowsPlatform) {
        $script:XorrisoCommand   = 'wsl'
        $script:XorrisoArgPrefix = @('xorriso')
    }
    else {
        $script:XorrisoCommand   = 'xorriso'
        $script:XorrisoArgPrefix = @()
    }

    Write-Log "xorriso invoker: $script:XorrisoCommand $($script:XorrisoArgPrefix -join ' ')" 'Info'
}

function Invoke-Xorriso {
    <#
    .SYNOPSIS
        Runs an xorriso command on any supported platform.
    .DESCRIPTION
        Takes arguments as an array and invokes the binary directly, so no
        shell parses the command line. This is what allows paths containing
        spaces to survive, and it removes the previous dependency on cmd.exe.

        Requires Resolve-XorrisoInvoker to have run first.
    #>
    param(
        [Parameter(Mandatory = $true)]
        [string[]]$Arguments,
        [Parameter(Mandatory = $false)]
        [string]$Description = "xorriso command"
    )

    if ([string]::IsNullOrWhiteSpace($script:XorrisoCommand)) {
        Write-Log "Invoke-Xorriso called before Resolve-XorrisoInvoker" 'Error'
        return $false
    }

    try {
        $allArgs = @($script:XorrisoArgPrefix) + $Arguments

        Write-Log "Executing: $Description" 'Info'
        Write-Log "Command: $script:XorrisoCommand $($allArgs -join ' ')" 'Info'

        $output = & $script:XorrisoCommand @allArgs 2>&1
        $exitCode = $LASTEXITCODE

        if ($exitCode -ne 0) {
            Write-Log "Command failed with exit code $exitCode" 'Warn'
            if ($output) {
                Write-Log "Output: $output" 'Warn'
            }
        } else {
            Write-Log "$Description completed successfully" 'Info'
        }

        return ($exitCode -eq 0)
    }
    catch {
        Write-Log "$Description failed: $($_.Exception.Message)" 'Error'
        return $false
    }
}

function Get-ModificationSummary {
    param([hashtable]$ISOInfo)

    $summary = @()
    $summary += "=================================================================================================="
    $summary += "                                    ISO MODIFICATION SUMMARY"
    $summary += "=================================================================================================="
    $summary += "Appliance Type: $ApplianceType"
    $summary += "Source ISO: $($ISOInfo.SourceISO)"
    $summary += "Target ISO: $($ISOInfo.TargetISO)"
    $summary += "Mode: $($ISOInfo.Mode)"

    if ($ISOInfo.BackupPath) {
        $summary += "Backup: $($ISOInfo.BackupPath)"
    }

    $summary += ""
    $summary += "CONFIGURATION:"
    $summary += "  GRUB Timeout: $GrubTimeout seconds"
    $summary += "  Keyboard: $KeyboardLayout"
    $summary += "  Timezone: $Timezone"
    $summary += "  Hostname: $Hostname"

    if ($UseDHCP) {
        $summary += "  Network: DHCP"
    } else {
        $summary += "  Network: Static IP ($StaticIP/$Subnet via $Gateway)"
        $summary += "  DNS: $($DNSServers -join ', ')"
    }
    if (-not $EnableIPv6) {
        $summary += "  IPv6: NOT disabled -- EnableIPv6 is inert (see Set-NetworkConfiguration)"
    }
    $summary += "  NTP: $($NtpServer -join ', ')"
    if ($HostsEntries.Count -gt 0) {
        $summary += "  Custom /etc/hosts: $($HostsEntries.Count) entr$(if ($HostsEntries.Count -eq 1) {'y'} else {'ies'}) appended"
        foreach ($entry in $HostsEntries) { $summary += "    $entry" }
    }

    $summary += ""
    $summary += "OPTIONAL FEATURES:"
    $summary += "  Debug: $(if ($ISOInfo.Debug) { 'Enabled' } else { 'Disabled' })"
    if($ApplianceType -eq "VSA"){
    $summary += "  Node Exporter: $(if ($NodeExporter) { 'Enabled' } else { 'Disabled' })"
    $summary += "  License Auto-Install: $(if ($LicenseVBRTune) { 'Enabled' } else { 'Disabled' })"
    $summary += "  VCSP Connection: $(if ($VCSPConnection) { 'Enabled' } else { 'Disabled' })"
    $summary += "  External Managers Installation: $(if ($ExternalManagersInstallationEnabled) { 'Enabled' } else { 'Disabled' }) (timeout ${ExternalManagersInstallationTimeout}s)"
    $summary += "  High Availability: $(if ($HighAvailabilityEnabled) { 'Enabled' } else { 'Disabled' }) (timeout ${HighAvailabilityTimeout}s)"
    }
    if($ApplianceType -in 'VIA','VIAiscsi','VIAHR'){
    $summary += "  Single Disk Appliance: $(if ($VIASingleDisk) { 'Enabled' } else { 'Disabled' })"
    }
    $summary += "=================================================================================================="

    return $summary -join "`n"
}

function Show-SuccessSummary {
    # Unified success banner -- called once from the main entry after the workflow switch.
    # Replaces the 4 duplicated blocks that lived at the end of each Invoke-* function.
    param([Parameter(Mandatory)][hashtable]$ISOInfo)

    Write-Host "`n==================================================================================================" -ForegroundColor Green
    Write-Host "                                        SUCCESS!" -ForegroundColor Green
    Write-Host "==================================================================================================" -ForegroundColor Green
    Write-Host "Customized ISO: $($ISOInfo.TargetISO)" -ForegroundColor Green
    if ($ISOInfo.BackupPath) {
        Write-Host "Backup created: $($ISOInfo.BackupPath)" -ForegroundColor Green
    }
    Write-Host "Appliance Type: $ApplianceType" -ForegroundColor Green
    Write-Host "Mode: $($ISOInfo.Mode)" -ForegroundColor Green
    Write-Host "Debug mode : $($ISOInfo.Debug)" -ForegroundColor DarkYellow
    Write-Host "==================================================================================================" -ForegroundColor Green
}

function Remove-TempCfgFile {
    # Unified cleanup of kickstart + grub.cfg working copies.
    # Used both by the success path (main entry) and the catch block (error path).
    # Relies on $script:ActiveCfgFile set at the top of each Invoke-* workflow.
    if (-not $CleanupCFGFiles) { return }
    @($script:ActiveCfgFile, "grub.cfg") | Where-Object { $_ } | ForEach-Object {
        if (Test-Path $_ -ErrorAction SilentlyContinue) {
            Remove-Item $_ -Force -ErrorAction SilentlyContinue
        }
    }
}

function Update-FileContent {
    param(
        [string]$FilePath,
        [string]$Pattern,
        [string]$Replacement
    )

    try {
        $content = Get-Content $FilePath 
        $content = $content -replace $Pattern, $Replacement
        Set-Content $FilePath $content 
        Write-Log "Updated with $Replacement in $FilePath" 'Info'
    }
    catch {
        Write-Log "Failed to update $FilePath`: $($_.Exception.Message)" 'Error'
        throw
    }
}

function Add-ContentAfterLine {
    param(
        [string]$FilePath,
        [string]$TargetLine,
        [string[]]$NewLines
    )

    try {
        $content = Get-Content $FilePath
        $newContent = [System.Collections.Generic.List[string]]::new($content.Count + $NewLines.Count)

        foreach ($line in $content) {
            $newContent.Add($line)
            if ($line -like "*$TargetLine*") {
                $newContent.AddRange([string[]]$NewLines)
                Write-Log "Added content after line: $TargetLine" 'Info'
            }
        }

        Set-Content -Path $FilePath -Value $newContent.ToArray()
    }
    catch {
        Write-Log "Failed to add content to $FilePath`: $($_.Exception.Message)" 'Error'
        throw
    }
}

function ConvertTo-LFLineEnding {
    param([Parameter(Mandatory)][string[]]$Files)

    Write-Log "Normalizing line endings..." 'Info'
    foreach ($file in $Files) {
        $content = Get-Content $file -Raw
        $content = $content.Replace("`r`n", "`n")
        Set-Content $file $content -NoNewline
    }
}

function Invoke-ISOExtractConfig {
    param(
        [Parameter(Mandatory)][string]$TargetISO,
        [Parameter(Mandatory)][string]$KickstartName
    )

    # -indev, not -dev: -dev acquires the drive READ-WRITE, and '-boot_image any replay'
    # marks the boot setup as a pending change, so xorriso commits a new session when it
    # releases the drive -- rewriting the source ISO during what is only a read.
    # That silently defeated CFGOnly, which forces InPlace with no working copy: a
    # "CFG only" run appended ~2.5 MiB to the user's original ISO (verified by md5 on
    # VeeamInfrastructureAppliance_13.1.1.18: 2704998400 -> 2707619840 bytes).
    # Extraction needs no boot-image handling at all -- 'replay' belongs to Invoke-ISOCommit,
    # which is the step that legitimately writes.
    $extractCommands = @(
        @('-indev', $TargetISO, '-osirrox', 'on', '-extract', $KickstartName, $KickstartName),
        @('-indev', $TargetISO, '-osirrox', 'on', '-extract', '/EFI/BOOT/grub.cfg', 'grub.cfg')
    )

    foreach ($cmdArgs in $extractCommands) {
        if (-not (Invoke-Xorriso -Arguments $cmdArgs -Description "Extract configuration files")) {
            throw "Failed to extract files from ISO"
        }
    }

    @($KickstartName, "grub.cfg") | ForEach-Object {
        if (-not (Test-Path $_)) {
            throw "Required file not extracted: $_"
        }
        Write-Log "File extracted: $_" 'Info'
    }
}

function Invoke-ISOCommit {
    param(
        [Parameter(Mandatory)][string]$TargetISO,
        [Parameter(Mandatory)][string]$KickstartName
    )

    Write-Log "Committing changes to ISO..." 'Info'

    # -dev must precede -boot_image: 'replay' needs the image already loaded.
    # 'replay' rather than 'keep' - keep drops the isohybrid MBR flag and the
    # isolinux boot-info-table, which breaks booting from a dd'd USB stick.
    $commitCommands = @(
        @('-dev', $TargetISO, '-boot_image', 'any', 'replay', '-rm', $KickstartName),
        @('-dev', $TargetISO, '-boot_image', 'any', 'replay', '-map', $KickstartName, $KickstartName),
        @('-dev', $TargetISO, '-boot_image', 'any', 'replay', '-rm', '/EFI/BOOT/grub.cfg'),
        @('-dev', $TargetISO, '-boot_image', 'any', 'replay', '-map', 'grub.cfg', '/EFI/BOOT/grub.cfg')
    )

    foreach ($cmdArgs in $commitCommands) {
        if (-not (Invoke-Xorriso -Arguments $cmdArgs -Description "Commit changes to ISO")) {
            throw "Failed to commit changes to ISO"
        }
    }

    Write-Log "ISO customization completed successfully!" 'Info'
}

function Set-GrubDefaultAndTimeout {
    param(
        [Parameter(Mandatory)][string]$DefaultLabel,
        [Parameter(Mandatory)][int]$Timeout
    )

    Update-FileContent -FilePath "grub.cfg" -Pattern 'set default=.*' -Replacement "set default=$DefaultLabel"
    Update-FileContent -FilePath "grub.cfg" -Pattern 'set timeout=.*' -Replacement "set timeout=$Timeout"
}

function Add-FolderToISO {
    param(
        [Parameter(Mandatory)][string]$TargetISO,
        [Parameter(Mandatory)][string]$LocalPath,
        [Parameter(Mandatory)][string]$ISOPath
    )

    if (-not (Test-Path $LocalPath)) { return }
    $cmdArgs = @('-dev', $TargetISO, '-boot_image', 'any', 'replay', '-map', $LocalPath, $ISOPath)
    Invoke-Xorriso -Arguments $cmdArgs -Description "Add $LocalPath folder to ISO" | Out-Null
}

#endregion

#region Configuration Functions

function Set-KeyboardLayout {
    param([string]$FilePath, [string]$Layout)

    Write-Log "Setting keyboard layout to $Layout" 'Info'
    Update-FileContent -FilePath $FilePath -Pattern "keyboard --xlayouts='[^']*'" -Replacement "keyboard --xlayouts='$Layout'"
}

function Set-Timezone {
    param([string]$FilePath, [string]$TimezoneValue)

    Write-Log "Setting timezone to $TimezoneValue" 'Info'
    Update-FileContent -FilePath $FilePath -Pattern "timezone [^\s]+ --utc" -Replacement "timezone $TimezoneValue --utc"
}

function Set-NetworkConfiguration {
    param(
        [string]$FilePath,
        [string]$Hostname,
        [switch]$UseDHCP,
        [string]$StaticIP,
        [string]$Subnet,
        [string]$Gateway,
        [string[]]$DNSServers,
        [bool]$EnableIPv6 = $true
    )

    Write-Log "Configuring network settings" 'Info'

    if ($UseDHCP) {
        $networkLine = "network --bootproto=dhcp --nodns --hostname=$Hostname"
        Write-Log "Using DHCP configuration" 'Info'
    } else {
        $DNSList = $DNSServers -join ","
        $networkLine = "network --bootproto=static --ip=$StaticIP --netmask=$Subnet --gateway=$Gateway --nameserver=$DNSList --hostname=$Hostname"
        Write-Log "Using static IP configuration: $StaticIP" 'Info'
    }

    # DISABLED -- does not have the intended effect on the appliance.
    # `--noipv6` is accepted by Anaconda and the generated kickstart looks right, but the
    # booted appliance still comes up with IPv6 active, so the option only produced a log
    # line claiming something that never happened. Parked rather than removed: the code is
    # correct as written, what is missing is understanding why Veeam's own configuration
    # brings IPv6 back. Not a priority.
    #
    # if (-not $EnableIPv6) {
    #     $networkLine += " --noipv6"
    #     Write-Log "IPv6 disabled (--noipv6 appended to network line)" 'Info'
    # }
    if (-not $EnableIPv6) {
        Write-Log "EnableIPv6=false is currently INERT: the appliance still boots with IPv6 enabled. The option is parked, not applied." 'Warn'
    }
    
    $content = Get-Content $FilePath
    $found = $false

    for ($i = 0; $i -lt $content.Count; $i++) {
        if ($content[$i] -match '^network\s') {
            $content[$i] = $networkLine
            $found = $true
            break
        }
    }

    if (-not $found) {
        for ($i = 0; $i -lt $content.Count; $i++) {
            if ($content[$i] -match '^timezone\s+') {
                $newContent = $content[0..$i] + $networkLine + $content[($i+1)..($content.Count-1)]
                $content = $newContent
                break
            }
        }
    }
    
    Set-Content $FilePath $content
    Write-Log "Network configuration applied" 'Info'

    # IPv6 kernel-level disable: --noipv6 on the `network` line is installer-time only.
    # To prevent the ipv6.ko module from loading on the booted system we inject
    # `ipv6.disable=1` into the kernel command line via two complementary mechanisms:
    #   1. `bootloader --append=...` kickstart directive (Anaconda writes to grub.cfg)
    #   2. sed into /etc/default/grub during %post (survives grub2-mkconfig regeneration
    #      that the Veeam kickstart does later in the same %post block -- this is the
    #      one that actually sticks, since Veeam's grub2-mkconfig wipes #1)
    # DISABLED together with the --noipv6 block above -- same reason: the appliance still
    # boots with IPv6 enabled. Add-KernelBootloaderParam and Get-DisableIPv6PostBlock are
    # deliberately left defined below so re-enabling is just uncommenting this block.
    #
    # if (-not $EnableIPv6) {
    #     Add-KernelBootloaderParam -FilePath $FilePath -Token 'ipv6.disable=1'
    #
    #     $ksContent = Get-Content $FilePath -Raw
    #     if ($ksContent -match 'log "Regenerate grub\.cfg"') {
    #         Add-ContentAfterLine -FilePath $FilePath -TargetLine 'log "Regenerate grub.cfg"' -NewLines (Get-DisableIPv6PostBlock)
    #     } else {
    #         Write-Log "Target 'log Regenerate grub.cfg' not found in kickstart; /etc/default/grub IPv6 injection skipped." 'Warn'
    #     }
    # }
}

function Add-KernelBootloaderParam {
    # Injects a kernel command-line token via the kickstart `bootloader --append="..."` directive.
    # If no `bootloader` line exists, a new one is inserted before the first `%pre` block.
    # Idempotent: re-running with the same token is a no-op.
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$Token
    )

    $content = Get-Content $FilePath -Raw
    $escapedToken = [regex]::Escape($Token)

    # Case 1: token already present in some bootloader line -> no-op
    if ($content -match "(?m)^bootloader[^\r\n]*$escapedToken") {
        Write-Log "Kernel param '$Token' already present in bootloader line of $FilePath; no change." 'Info'
        return
    }

    if ($content -match '(?m)^bootloader\b') {
        # Case 2: bootloader exists with --append="..." -> extend it
        if ($content -match '(?m)^(bootloader[^\r\n]*--append=")([^"]*)(")') {
            $content = $content -replace '(?m)^(bootloader[^\r\n]*--append=")([^"]*)(")', "`${1}`${2} $Token`${3}"
            Write-Log "Extended existing bootloader --append with '$Token' in $FilePath." 'Info'
        }
        # Case 3: bootloader exists without --append -> add --append="..."
        else {
            $content = $content -replace '(?m)^(bootloader[^\r\n]*)$', "`${1} --append=`"$Token`""
            Write-Log "Added --append=`"$Token`" to existing bootloader line in $FilePath." 'Info'
        }
    }
    elseif ($content -match '(?m)^%pre\b') {
        # Case 4: no bootloader line at all -> insert one before the first %pre
        $newLines = "# IPv6 disabled at kernel level (autodeploy EnableIPv6=`$false)`nbootloader --append=`"$Token`"`n`n"
        $content = $content -replace '(?m)^(%pre\b)', "$newLines`${1}"
        Write-Log "Inserted new 'bootloader --append=`"$Token`"' line before first %pre block in $FilePath." 'Info'
    }
    else {
        Write-Log "No 'bootloader' nor '%pre' line found in $FilePath; cannot inject kernel param '$Token'." 'Warn'
        return
    }

    Set-Content $FilePath $content -NoNewline
}

function Set-DebugSSHModifications {
    param([string]$FilePath)

    if (-not $Debug) {
        return
    }

    Write-Log "Applying DEBUG mode SSH modifications..." 'Warn'

    # Single-pass refactor: 1 read + in-memory regex replaces + 1 line-pass + 1 write
    # (was 6 reads + 6 writes across separate blocks)
    $raw = [System.IO.File]::ReadAllText($FilePath)

    $raw = $raw -replace 'rootpw --iscrypted --lock \*', 'rootpw --allow-ssh --plaintext 123q123Q123!123'
    Write-Log "Changed root password to plaintext" 'Info'

    $raw = $raw -replace 'user --name root --shell /sbin/nologin.*', 'user --name root --shell /bin/bash'
    Write-Log "Removed root user nologin configuration" 'Info'

    $sshRootBlock = "`$1`n`nlog 'Temporary enable ssh root access in testing purposes'`ncat > /etc/ssh/sshd_config.d/00-complianceascode-hardening.conf << EOF`nAllowGroups veeam-grp-admin root`nPermitRootLogin yes`nEOF`nsystemctl restart sshd"
    $raw = $raw -replace 'echo "AllowGroups veeam-grp-admin".*', $sshRootBlock
    Write-Log "Added SSH root access configuration" 'Info'

    $sourceLines = $raw -split "`r?`n"
    $lines = [System.Collections.Generic.List[string]]::new($sourceLines.Count + 16)
    $foundVHM = $false
    foreach ($line in $sourceLines) {
        if ($line -like "*systemctl disable sshd.service*") { continue }

        if ($line -like "*log 'Install static packages'*" -or $line -like '*log "Install static packages"*') {
            $lines.Add("log 'Temporary allow 22 port in kickstart in debug purposes'")
            $lines.Add("cp /usr/lib/firewalld/zones/drop.xml /etc/firewalld/zones/drop.xml")
            $lines.Add('sed -i "/<forward\/>/i \  <service name=\"ssh\"/>" /etc/firewalld/zones/drop.xml')
        }

        $lines.Add($line)

        if (-not $foundVHM -and $line -like '*systemctl enable veeamhostmanager.service*') {
            $lines.Add('chage -d $(date +%Y-%m-%d) root')
            $lines.Add('chage -d $(date +%Y-%m-%d) veeamadmin')
            $lines.Add('chage -d $(date +%Y-%m-%d) veeamso')
            $lines.Add('chage -d $(date +%Y-%m-%d) veeamtui')
            $lines.Add('usermod -s /bin/bash root')
            $foundVHM = $true
        }
    }
    Write-Log "Removed systemctl disable sshd.service lines" 'Info'
    Write-Log "Added SSH firewall rule before static packages" 'Info'
    Write-Log "reset password expiration for users" 'Info'

    Set-Content -Path $FilePath -Value $lines.ToArray()

    Write-Log "DEBUG mode SSH modifications completed" 'Warn'
}

#endregion

#region Dynamic Configuration Block Functions

function Get-CustomVBRBlock {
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
   
    return $block
}

function Get-CustomVCSPBlock3 {
# v2.8: the legacy `touch /etc/veeam/allow_external_managers_installation` /
# `rm -f` mechanism is gone. VSA 13.1 manages this via vbr_init.cfg's
# `externalManagersInstallation.enabled` + `.timeout=<sec>` (auto-disable on expiry).
# A pre-flight check in Invoke-VSA also ensures EM=true whenever VCSPConnection=true.
$bashScript =
@"
#==============================================================================
# Add to Service Provider
#==============================================================================
echo 'Adding to Service Provider with Mgmt Agent'

ATTEMPT=1
SUCCESS=0
while [ `$ATTEMPT -le 3 ]; do
    echo "[Attempt `$ATTEMPT/3] Running Powershell to add cloud provider"
    if pwsh -Command '
        # Fix 1: cmdlet errors must be terminating, otherwise the final Write-Host masks them
        # and pwsh exits 0 even when Add-VBRCloudProvider failed.
        `$ErrorActionPreference = "Stop"
        try {
            Import-Module /opt/veeam/powershell/Veeam.Backup.PowerShell/Veeam.Backup.PowerShell.psd1

            `$credentials = Get-VBRCloudProviderCredentials -Name "$VCSPLogin" -ErrorAction SilentlyContinue
            if (-not `$credentials) {
                Write-Host "Credentials not found, creating new credentials"
                Add-VBRCloudProviderCredentials -Name "$VCSPLogin" -Password "$VCSPPassword"
                `$credentials = Get-VBRCloudProviderCredentials -Name "$VCSPLogin"
            } else {
                Write-Host "Credentials found"
            }

            Write-Host "Adding cloud provider..."
            Add-VBRCloudProvider -Address "$VCSPUrl" -Credentials `$credentials -InstallManagementAgent -Force | Out-Null

            # Fix 3: verify the provider was actually saved. Without this, a silent failure
            # (cmdlet error printed but not thrown) would still report success.
            `$verify = Get-VBRCloudProvider -Address "$VCSPUrl" -ErrorAction SilentlyContinue
            if (-not `$verify) {
                throw "Add-VBRCloudProvider returned without error but Get-VBRCloudProvider cannot find the provider afterwards."
            }
            Write-Host "OK: cloud provider verified (Id=`$(`$verify.Id))"
        }
        catch {
            # Fix 2: print the actual error message and exit non-zero so bash retry triggers.
            Write-Host "[ERROR] `$(`$_.Exception.Message)"
            exit 1
        }
        '; then
        echo "[SUCCESS] Powershell add provider worked on attempt number `$ATTEMPT"
        SUCCESS=1
        break
    else
        echo "[FAILED] adding cloud provider `$ATTEMPT"
        if [ `$ATTEMPT -lt 3 ]; then
            echo "Waiting 15 seconds before retry..."
            sleep 15
        fi
    fi
    ATTEMPT=`$((ATTEMPT + 1))
done

if [ `$SUCCESS -eq 0 ]; then
    echo '[ERROR] Failed to add service provider after 3 attempts'
    exit 1
fi

echo 'OK : Added to Service Provider successfully'
sleep 2
# Note: external managers installation is managed via vbr_init.cfg (auto-disable
# after externalManagersInstallation.timeout expires) -- no explicit flag cleanup needed.
"@
    return $bashScript -replace "`r`n", "`n"
}

function Get-CopyLicenseBlock {
    return @(
        "# Copy Veeam license file from ISO to OS",
        "log 'starting license file copy'",
        "mkdir -p /mnt/sysimage/etc/veeam/license/",
        "if [ -f /mnt/install/repo/license/$LicenseFile ]; then",
        "  cp -f /mnt/install/repo/license/$LicenseFile /mnt/sysimage/etc/veeam/license/$LicenseFile",
        "  chmod 600 /mnt/sysimage/etc/veeam/license/$LicenseFile",
        "  chown root:root /mnt/sysimage/etc/veeam/license/$LicenseFile",
        "fi",
        "log 'license file copy completed'"
    )
}

function Get-NodeExporterEnableBlock {
    # VSA 13.1+: node_exporter is built-in via VBR. Enable via PowerShell cmdlet.
    # Verification: http://<VSA>/metrics (or https://<VSA>/metrics with -EnableTLS).
    $cmdLine = if ($NodeExporterTLSEnabled) {
        "Set-VBRNodeExporterOptions -EnableMetricsSharing -EnableTLS"
    } else {
        "Set-VBRNodeExporterOptions -EnableMetricsSharing"
    }
    return @(
        "echo 'Enabling node_exporter metrics sharing'",
        "pwsh -Command '",
        "Import-Module /opt/veeam/powershell/Veeam.Backup.PowerShell/Veeam.Backup.PowerShell.psd1",
        "$cmdLine",
        "'",
        "echo 'node_exporter metrics sharing enabled (verify: http(s)://<VSA>/metrics)'"
    )
}

function Get-DisableIPv6PostBlock {
    # Injects `ipv6.disable=1` into /etc/default/grub's GRUB_CMDLINE_LINUX so the param
    # survives the grub2-mkconfig regeneration done later in the Veeam kickstart %post.
    # Idempotent (grep guard avoids double-add on reruns).
    return @(
        '# Disable IPv6 at kernel level (autodeploy EnableIPv6=$false)',
        '# Inject ipv6.disable=1 into /etc/default/grub so it survives grub2-mkconfig regeneration',
        'grep -q "ipv6\.disable=1" /etc/default/grub || sed -i ''/^GRUB_CMDLINE_LINUX=/ s/"$/ ipv6.disable=1"/'' /etc/default/grub',
        'log "IPv6 disabled via /etc/default/grub GRUB_CMDLINE_LINUX"'
    )
}

function Get-HostsFileBlock {
    # Appends the JSON's HostsEntries to /etc/hosts, inside the chroot %post so the
    # path is the installed system's own /etc/hosts.
    #
    # Append (>>), never overwrite: the stock file carries the localhost / localhost4
    # and ::1 / localhost6 entries that a great deal of local software depends on, and
    # replacing it wholesale is a hard failure mode to diagnose on a booted appliance.
    #
    # Quoted 'EOF' terminator: entries are written literally, so an alias containing
    # $ or a backtick cannot be expanded by bash while the kickstart runs as root.
    # Test-ParameterSafety has already rejected the only two inputs that could break
    # out of this heredoc (embedded newlines, and a bare 'EOF' entry).
    #
    # The marker comments make it obvious on a running appliance which lines came from
    # autodeploy and which shipped with the image.
    return @(
        "log 'starting custom /etc/hosts entries'",
        "cat << 'EOF' >> /etc/hosts",
        "",
        "# --- autodeploy: custom entries (begin) ---"
    ) + [string[]]$HostsEntries + @(
        "# --- autodeploy: custom entries (end) ---",
        "EOF",
        "log 'custom /etc/hosts entries added ($($HostsEntries.Count))'"
    )
}

function Get-VeeamHostConfigBlock {
    # v2.8 (VSA 13.1 only): externalManagersInstallation + highAvailability config lines.
    # These options are managed by Veeam Host Manager and only apply to VSA.
    # VIA/VIAiscsi/VIAHR do not have a host manager that understands these keys.
    $extraConfigLines = if ($ApplianceType -eq "VSA") {
        @(
            "externalManagersInstallation.enabled=$(if ($ExternalManagersInstallationEnabled) { 'true' } else { 'false' })",
            "externalManagersInstallation.timeout=$ExternalManagersInstallationTimeout",
            "highAvailability.enabled=$(if ($HighAvailabilityEnabled) { 'true' } else { 'false' })",
            "highAvailability.timeout=$HighAvailabilityTimeout"
        )
    } else { @() }

    # v2.8: VSA 13.1 replaces the GRUB-based VIA role selection with a declarative
    # applianceRole.role config in vbr_init.cfg. VSA has its own ISO and omits the line.
    $roleLine = switch ($ApplianceType) {
        "VIA"      { @("applianceRole.role=vbproxy") }
        "VIAiscsi" { @("applianceRole.role=vbproxy", "applianceRole.iSCSI=true") }
        "VIAHR"    { @("applianceRole.role=veeam-lhr") }
        default    { @() }
    }

    return @(
        "log 'starting Veeam Host Manager configuration'",
        "###############################################################################",
        "# Automatic Host Manager configuration file",
        "###############################################################################",
        # Quoted 'EOF' terminator: the lines below are literal key=value config entries.
        # Quoting prevents bash on the appliance from expanding any $, backtick, or $(...)
        # that legitimately appears inside a password/MFA key/token value during %post.
        "cat << 'EOF' >> /etc/veeam/vbr_init.cfg",
        "veeamadmin.password=$VeeamAdminPassword",
        "veeamadmin.mfaSecretKey=$VeeamAdminMfaSecretKey",
        "veeamadmin.isMfaEnabled=$VeeamAdminIsMfaEnabled",
        "veeamso.password=$VeeamSoPassword",
        "veeamso.mfaSecretKey=$VeeamSoMfaSecretKey",
        "veeamso.isMfaEnabled=$VeeamSoIsMfaEnabled",
        "veeamso.recoveryToken=$VeeamSoRecoveryToken",
        "veeamso.isEnabled=$VeeamSoIsEnabled",
        "ntp.servers=$($NtpServer -join ';')",
        "ntp.runSync=$NtpRunSync"
    ) + $extraConfigLines + $roleLine + @(
        "vbr_control.runInitIso=true",
        "vbr_control.runStart=true",
        "EOF",
        "###############################################################################",
        "#  Automatic Host Manager configuration TRIGGER AFTER REBOOT",
        "###############################################################################",
        "log 'starting /etc/veeam/veeam-init.sh'",
        "cat << 'EOF' >> /etc/veeam/veeam-init.sh",
        "#!/bin/bash",
        "set -eE -u -o pipefail",
        "# Configuration logging",
        "exec > >(tee -a '/var/log/veeam_init.log') 2>&1",
        "echo 'Applying initial Veeam configuration...'",
        "/opt/veeam/hostmanager/veeamhostmanager --apply_init_config /etc/veeam/vbr_init.cfg",
        "echo 'Disabling veeam-init service...'",
        "systemctl disable veeam-init",
        "echo 'OK : Service disabled'",
        "echo 'Restarting getty services...'",
        "systemctl restart getty@tty1.service",
        "systemctl restart getty@tty2.service",
        "systemctl restart getty@tty3.service",
        "systemctl restart getty@tty4.service",
        "systemctl restart getty@tty5.service",
        "echo 'OK : Getty services restarted'",
        "echo '==========================================='",
        "echo 'Veeam Appliance Initialization Completed Successfully'",
        "echo '==========================================='",
        "echo 'All logs consolidated in: /var/log/veeam_init.log'",
        "echo '==========================================='",
        "EOF",
        "log 'end of /etc/veeam/veeam-init.sh'",
        "chmod +x /etc/veeam/veeam-init.sh",
        "log 'creation of /etc/systemd/system/veeam-init.service'",
        "# Create systemd service",
        "cat << EOF >> /etc/systemd/system/veeam-init.service",
        "[Unit]",
        "Description=One-shot daemon to run /opt/veeam/hostmanager/veeamhostmanager at next boot",
        "[Service]",
        "Type=oneshot",
        "ExecStart=/etc/veeam/veeam-init.sh",
        "RemainAfterExit=no",
        "[Install]",
        "WantedBy=multi-user.target",
        "EOF",
        "systemctl enable veeam-init.service",
        "log 'Veeam Host Manager configuration completed'",
        "log 'end of log /var/log/appliance-installation-logs/post-install.log'"
    )
}

#endregion

#region VSA Region Function

function Invoke-VSA {
    Write-Log "=================================================================================================="
    Write-Log "                         VSA WORKFLOW - VEEAM SOFTWARE APPLIANCE"
    Write-Log "=================================================================================================="

    $script:ActiveCfgFile = "vbr-ks.cfg"

    Write-Log "Config only set to $CFGOnly" 'Info'
    if($CFGOnly){
        $script:CleanupCFGFiles=$false
        $script:InPlace=$true
        $script:CreateBackup=$false
    }

    if (-not (Test-Prerequisites)) {
        throw "Prerequisites check failed. Please resolve the issues above."
    }

    # VIA-only flag: VIASingleDisk has no effect on VSA (VSA has its own ISO with no Single Disk entry).
    if ($VIASingleDisk) {
        throw "VIASingleDisk=true is only supported for ApplianceType='VIA', 'VIAiscsi', or 'VIAHR'. Current ApplianceType is 'VSA'. Set VIASingleDisk=false in your JSON or change ApplianceType to a VIA workflow."
    }

    # v2.8 consistency: VCSP integration requires external managers installation enabled.
    # The legacy `/etc/veeam/allow_external_managers_installation` touch-file mechanism
    # was removed -- now vbr_init.cfg's externalManagersInstallation.enabled must be true.
    if ($VCSPConnection -and -not $ExternalManagersInstallationEnabled) {
        Write-Log "VCSPConnection=true requires ExternalManagersInstallationEnabled=true; auto-enabling for this run." 'Warn'
        $script:ExternalManagersInstallationEnabled = $true
    }

    if (-not $UseDHCP) {
        if ([string]::IsNullOrWhiteSpace($StaticIP) -or
            [string]::IsNullOrWhiteSpace($Subnet) -or
            [string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Static IP configuration requires StaticIP, Subnet, and Gateway parameters"
        }
    }

    $isoInfo = Initialize-ISOOperation

    Write-Host "`n$(Get-ModificationSummary -ISOInfo $isoInfo)" -ForegroundColor Yellow
    Write-Host "`nPress Enter to continue or Ctrl+C to abort..." -ForegroundColor Cyan
    $null = Read-Host  # discard return value -- otherwise it pollutes the function pipeline

    Write-Log "Extracting configuration files from ISO..." 'Info'

    Invoke-ISOExtractConfig -TargetISO $isoInfo.TargetISO -KickstartName "vbr-ks.cfg"

    #####
    #GRUB
    #####

    Write-Log "Configuring GRUB bootloader..." 'Info'
    Update-FileContent -FilePath "grub.cfg" -Pattern '^(.*inst.ks=hd:LABEL=VeeamSA:/vbr-ks.cfg quiet.*)$' -Replacement '${1} inst.assumeyes'
    $newDefault = '"Veeam Backup & Replication>Install - fresh install, wipes everything (including local backups)"'
    Set-GrubDefaultAndTimeout -DefaultLabel $newDefault -Timeout $GrubTimeout

    #####
    #KSICKSTART
    #####

    Write-Log "Configuring Kickstart file..." 'Info'
    Set-KeyboardLayout -FilePath "vbr-ks.cfg" -Layout $KeyboardLayout
    Set-Timezone -FilePath "vbr-ks.cfg" -TimezoneValue $Timezone

    if ($UseDHCP) {
        Set-NetworkConfiguration -FilePath "vbr-ks.cfg" -Hostname $Hostname -UseDHCP:$true -EnableIPv6 $EnableIPv6
    } else {
        Set-NetworkConfiguration -FilePath "vbr-ks.cfg" -Hostname $Hostname -StaticIP $StaticIP -Subnet $Subnet -Gateway $Gateway -DNSServers $DNSServers -EnableIPv6 $EnableIPv6
    }

    Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "mkdir -p /var/log/veeam/" -NewLines @("touch /etc/veeam/cockpit_auto_test_disable_init")

    # Custom /etc/hosts entries (all appliance types). Anchored on the same early line
    # as the cockpit touch above: this lands inside the chroot %post right after log()
    # is defined, so /etc/hosts is in place before Veeam Host Manager configuration
    # runs further down -- anything in that later block that resolves a name benefits.
    # Note Add-ContentAfterLine inserts immediately after the anchor, so this block ends
    # up just ABOVE the cockpit touch line injected by the call above. Order is
    # irrelevant here; both are independent one-shot writes.
    if ($HostsEntries.Count -gt 0) {
        Write-Log "Adding $($HostsEntries.Count) custom /etc/hosts entr$(if ($HostsEntries.Count -eq 1) {'y'} else {'ies'})..." 'Info'
        Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "mkdir -p /var/log/veeam/" -NewLines (Get-HostsFileBlock)
    }

    Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine 'find /etc/yum.repos.d/ -type f -not -name "*veeam*" -delete' -NewLines (Get-VeeamHostConfigBlock)
 
    #####
    #Optional Modifications 
    #####

    #####
    #SSh modifications for DEBUG mode
    #####

    if ($Debug) {
        Set-DebugSSHModifications -FilePath "vbr-ks.cfg"
    }
    
    #####
    #VCSP Configuration
    #####

    if ($VCSPConnection) {
        Write-Log "Adding VCSP configuration..." 'Info'
        Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "/opt/veeam/hostmanager/veeamhostmanager --apply_init_config /etc/veeam/vbr_init.cfg" -NewLines (Get-CustomVCSPBlock3)
    }

    #####
    #VBR License Configuration
    #####

    if ($LicenseVBRTune) {
        Write-Log "Adding license configuration..." 'Info'
        Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "/opt/veeam/hostmanager/veeamhostmanager --apply_init_config /etc/veeam/vbr_init.cfg" -NewLines (Get-CustomVBRBlock)
        Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "/usr/bin/cp -rv /tmp/*.* /mnt/sysimage/var/log/appliance-installation-logs/" -NewLines (Get-CopyLicenseBlock)
        if (-not $CFGOnly) {
            Add-FolderToISO -TargetISO $isoInfo.TargetISO -LocalPath "license" -ISOPath "/license"
        }
    }

    #####
    #Node Exporter Configuration
    #####

    if ($NodeExporter) {
        Write-Log "Enabling node_exporter metrics sharing (TLS=$NodeExporterTLSEnabled)..." 'Info'
        Add-ContentAfterLine -FilePath "vbr-ks.cfg" -TargetLine "/opt/veeam/hostmanager/veeamhostmanager --apply_init_config /etc/veeam/vbr_init.cfg" -NewLines (Get-NodeExporterEnableBlock)
    }

    #####
    ##Normalize line endings & commit changes to ISO
    #####

    ConvertTo-LFLineEnding -Files @("vbr-ks.cfg", "grub.cfg")

    if(-not $CFGOnly){
        Invoke-ISOCommit -TargetISO $isoInfo.TargetISO -KickstartName "vbr-ks.cfg"
    }

    return $isoInfo
}

#endregion

#region VIA Region Function

function Invoke-VIA {
    Write-Log "=================================================================================================="
    Write-Log "                         VIA WORKFLOW - VEEAM INFRASTRUCTURE APPLIANCE"
    Write-Log "=================================================================================================="

    $CFGname = "proxy-ks.cfg"
    $script:ActiveCfgFile = $CFGname

    Write-Log "Config only set to $CFGOnly" 'Info'
    if($CFGOnly){
        $script:CleanupCFGFiles=$false
        $script:InPlace=$true
        $script:CreateBackup=$false
    }

    if (-not (Test-Prerequisites)) {
        throw "Prerequisites check failed. Please resolve the issues above."
    }

    # VSA-only feature flags must NOT be set on non-VSA workflows -- these features rely on
    # Veeam.Backup.PowerShell / VBR license which only exist on VSA.
    $vsaOnlyFlags = [ordered]@{
        VCSPConnection = $VCSPConnection
        LicenseVBRTune = $LicenseVBRTune
        NodeExporter   = $NodeExporter
    }
    foreach ($pair in $vsaOnlyFlags.GetEnumerator()) {
        if ($pair.Value) {
            throw "$($pair.Key)=true is only supported for ApplianceType='VSA'. Current ApplianceType is '$ApplianceType'. Set $($pair.Key)=false in your JSON or change ApplianceType to 'VSA'."
        }
    }

    if (-not $UseDHCP) {
        if ([string]::IsNullOrWhiteSpace($StaticIP) -or 
            [string]::IsNullOrWhiteSpace($Subnet) -or 
            [string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Static IP configuration requires StaticIP, Subnet, and Gateway parameters"
        }
    }

    $isoInfo = Initialize-ISOOperation
    
    Write-Host "`n$(Get-ModificationSummary -ISOInfo $isoInfo)" -ForegroundColor Yellow
    Write-Host "`nPress Enter to continue or Ctrl+C to abort..." -ForegroundColor Cyan
    $null = Read-Host  # discard return value -- otherwise it pollutes the function pipeline

    Write-Log "Extracting configuration files from ISO..." 'Info'

    Invoke-ISOExtractConfig -TargetISO $isoInfo.TargetISO -KickstartName $CFGname

    Write-Log "Configuring GRUB bootloader..." 'Info'
    # Broadened regex (v2.8): drops the `quiet` requirement so both the Standard kernel line
    # (`...VeeamJeOS:/<CFGname> quiet inst.assumeyes`) AND the Single Disk variant
    # (`...VeeamJeOS:/<CFGname> inst.vsingledisk quiet`) get inst.assumeyes appended.
    $pattern = "^(.*LABEL=VeeamJeOS:/$CFGname.*)$"
    Update-FileContent -FilePath "grub.cfg" -Pattern $pattern -Replacement '${1} inst.assumeyes'
    $newDefault = if ($VIASingleDisk) {
        '"Single-Disk Deployment>Install - fresh install, wipes everything on all devices"'
    } else {
        '"Standard (Multi-Disk) Deployment>Install - fresh install, wipes everything (including local backups)"'
    }
    Set-GrubDefaultAndTimeout -DefaultLabel $newDefault -Timeout $GrubTimeout

    Write-Log "Configuring Kickstart file..." 'Info'
    Set-KeyboardLayout -FilePath "$CFGname" -Layout $KeyboardLayout
    Set-Timezone -FilePath "$CFGname" -TimezoneValue $Timezone

    if ($UseDHCP) {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -UseDHCP:$true -EnableIPv6 $EnableIPv6
    } else {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -StaticIP $StaticIP -Subnet $Subnet -Gateway $Gateway -DNSServers $DNSServers -EnableIPv6 $EnableIPv6
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines @("touch /etc/veeam/cockpit_auto_test_disable_init")

    # Custom /etc/hosts entries (all appliance types). Anchored on the same early line
    # as the cockpit touch above: this lands inside the chroot %post right after log()
    # is defined, so /etc/hosts is in place before Veeam Host Manager configuration
    # runs further down -- anything in that later block that resolves a name benefits.
    # Note Add-ContentAfterLine inserts immediately after the anchor, so this block ends
    # up just ABOVE the cockpit touch line injected by the call above. Order is
    # irrelevant here; both are independent one-shot writes.
    if ($HostsEntries.Count -gt 0) {
        Write-Log "Adding $($HostsEntries.Count) custom /etc/hosts entr$(if ($HostsEntries.Count -eq 1) {'y'} else {'ies'})..." 'Info'
        Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines (Get-HostsFileBlock)
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine 'find /etc/yum.repos.d/ -type f -not -name "*veeam*" -delete' -NewLines (Get-VeeamHostConfigBlock)
    #####
    #Optional Modifications 
    #####

    #####
    #SSh modifications for DEBUG mode
    #####
    if ($Debug) {
        Set-DebugSSHModifications -FilePath "$CFGname"
    }

    ConvertTo-LFLineEnding -Files @($CFGname, "grub.cfg")

    if(-not $CFGOnly){
        Invoke-ISOCommit -TargetISO $isoInfo.TargetISO -KickstartName $CFGname
    }

    return $isoInfo
}

#endregion

#region VIAiscsi Region Function

function Invoke-VIAiscsi {
    Write-Log "=================================================================================================="
    Write-Log "                         VIA WORKFLOW - Veeam Infrastructure Appliance (iSCSI / NVMe-TCP proxy)"
    Write-Log "=================================================================================================="

    $CFGname = "proxy-ks.cfg"
    $script:ActiveCfgFile = $CFGname

    Write-Log "Config only set to $CFGOnly" 'Info'
    if($CFGOnly){
        $script:CleanupCFGFiles=$false
        $script:InPlace=$true
        $script:CreateBackup=$false
    }

    if (-not (Test-Prerequisites)) {
        throw "Prerequisites check failed. Please resolve the issues above."
    }

    # VSA-only feature flags must NOT be set on non-VSA workflows -- these features rely on
    # Veeam.Backup.PowerShell / VBR license which only exist on VSA.
    $vsaOnlyFlags = [ordered]@{
        VCSPConnection = $VCSPConnection
        LicenseVBRTune = $LicenseVBRTune
        NodeExporter   = $NodeExporter
    }
    foreach ($pair in $vsaOnlyFlags.GetEnumerator()) {
        if ($pair.Value) {
            throw "$($pair.Key)=true is only supported for ApplianceType='VSA'. Current ApplianceType is '$ApplianceType'. Set $($pair.Key)=false in your JSON or change ApplianceType to 'VSA'."
        }
    }

    if (-not $UseDHCP) {
        if ([string]::IsNullOrWhiteSpace($StaticIP) -or 
            [string]::IsNullOrWhiteSpace($Subnet) -or 
            [string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Static IP configuration requires StaticIP, Subnet, and Gateway parameters"
        }
    }

    $isoInfo = Initialize-ISOOperation
    
    Write-Host "`n$(Get-ModificationSummary -ISOInfo $isoInfo)" -ForegroundColor Yellow
    Write-Host "`nPress Enter to continue or Ctrl+C to abort..." -ForegroundColor Cyan
    $null = Read-Host  # discard return value -- otherwise it pollutes the function pipeline

    Write-Log "Extracting configuration files from ISO..." 'Info'

    Invoke-ISOExtractConfig -TargetISO $isoInfo.TargetISO -KickstartName $CFGname

    Write-Log "Configuring GRUB bootloader..." 'Info'
    # Broadened regex (v2.8): drops the `quiet` requirement so both the Standard kernel line
    # (`...VeeamJeOS:/<CFGname> quiet inst.assumeyes`) AND the Single Disk variant
    # (`...VeeamJeOS:/<CFGname> inst.vsingledisk quiet`) get inst.assumeyes appended.
    $pattern = "^(.*LABEL=VeeamJeOS:/$CFGname.*)$"
    Update-FileContent -FilePath "grub.cfg" -Pattern $pattern -Replacement '${1} inst.assumeyes'
    $newDefault = if ($VIASingleDisk) {
        '"Single-Disk Deployment>Install - fresh install, wipes everything on all devices"'
    } else {
        '"Standard (Multi-Disk) Deployment>Install - fresh install, wipes everything (including local backups)"'
    }
    Set-GrubDefaultAndTimeout -DefaultLabel $newDefault -Timeout $GrubTimeout

    Write-Log "Configuring Kickstart file..." 'Info'
    Set-KeyboardLayout -FilePath "$CFGname" -Layout $KeyboardLayout
    Set-Timezone -FilePath "$CFGname" -TimezoneValue $Timezone

    if ($UseDHCP) {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -UseDHCP:$true -EnableIPv6 $EnableIPv6
    } else {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -StaticIP $StaticIP -Subnet $Subnet -Gateway $Gateway -DNSServers $DNSServers -EnableIPv6 $EnableIPv6
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines @("touch /etc/veeam/cockpit_auto_test_disable_init")

    # Custom /etc/hosts entries (all appliance types). Anchored on the same early line
    # as the cockpit touch above: this lands inside the chroot %post right after log()
    # is defined, so /etc/hosts is in place before Veeam Host Manager configuration
    # runs further down -- anything in that later block that resolves a name benefits.
    # Note Add-ContentAfterLine inserts immediately after the anchor, so this block ends
    # up just ABOVE the cockpit touch line injected by the call above. Order is
    # irrelevant here; both are independent one-shot writes.
    if ($HostsEntries.Count -gt 0) {
        Write-Log "Adding $($HostsEntries.Count) custom /etc/hosts entr$(if ($HostsEntries.Count -eq 1) {'y'} else {'ies'})..." 'Info'
        Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines (Get-HostsFileBlock)
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine 'find /etc/yum.repos.d/ -type f -not -name "*veeam*" -delete' -NewLines (Get-VeeamHostConfigBlock)
    #####
    #Optional Modifications
    #####

    #####
    #SSh modifications for DEBUG mode
    #####
    if ($Debug) {
        Set-DebugSSHModifications -FilePath "$CFGname"
    }

    ConvertTo-LFLineEnding -Files @($CFGname, "grub.cfg")

    if(-not $CFGOnly){
        Invoke-ISOCommit -TargetISO $isoInfo.TargetISO -KickstartName $CFGname
    }

    return $isoInfo
}

#endregion

#region VIAHR Region Function

function Invoke-VIAHR {
    Write-Log "=================================================================================================="
    Write-Log "                         VIA WORKFLOW - Veeam Hardened Repository"
    Write-Log "=================================================================================================="

    $CFGname = "proxy-ks.cfg"
    $script:ActiveCfgFile = $CFGname

    Write-Log "Config only set to $CFGOnly" 'Info'
    if($CFGOnly){
        $script:CleanupCFGFiles=$false
        $script:InPlace=$true
        $script:CreateBackup=$false
    }

    if (-not (Test-Prerequisites)) {
        throw "Prerequisites check failed. Please resolve the issues above."
    }

    # VSA-only feature flags must NOT be set on non-VSA workflows -- these features rely on
    # Veeam.Backup.PowerShell / VBR license which only exist on VSA.
    $vsaOnlyFlags = [ordered]@{
        VCSPConnection = $VCSPConnection
        LicenseVBRTune = $LicenseVBRTune
        NodeExporter   = $NodeExporter
    }
    foreach ($pair in $vsaOnlyFlags.GetEnumerator()) {
        if ($pair.Value) {
            throw "$($pair.Key)=true is only supported for ApplianceType='VSA'. Current ApplianceType is '$ApplianceType'. Set $($pair.Key)=false in your JSON or change ApplianceType to 'VSA'."
        }
    }

    if (-not $UseDHCP) {
        if ([string]::IsNullOrWhiteSpace($StaticIP) -or 
            [string]::IsNullOrWhiteSpace($Subnet) -or 
            [string]::IsNullOrWhiteSpace($Gateway)) {
            throw "Static IP configuration requires StaticIP, Subnet, and Gateway parameters"
        }
    }

    $isoInfo = Initialize-ISOOperation
    
    Write-Host "`n$(Get-ModificationSummary -ISOInfo $isoInfo)" -ForegroundColor Yellow
    Write-Host "`nPress Enter to continue or Ctrl+C to abort..." -ForegroundColor Cyan
    $null = Read-Host  # discard return value -- otherwise it pollutes the function pipeline

    Write-Log "Extracting configuration files from ISO..." 'Info'

    Invoke-ISOExtractConfig -TargetISO $isoInfo.TargetISO -KickstartName $CFGname

    Write-Log "Configuring GRUB bootloader..." 'Info'
    # Broadened regex (v2.8): drops the `quiet` requirement so both the Standard kernel line
    # (`...VeeamJeOS:/<CFGname> quiet inst.assumeyes`) AND the Single Disk variant
    # (`...VeeamJeOS:/<CFGname> inst.vsingledisk quiet`) get inst.assumeyes appended.
    $pattern = "^(.*LABEL=VeeamJeOS:/$CFGname.*)$"
    Update-FileContent -FilePath "grub.cfg" -Pattern $pattern -Replacement '${1} inst.assumeyes'
    $newDefault = if ($VIASingleDisk) {
        '"Single-Disk Deployment>Install - fresh install, wipes everything on all devices"'
    } else {
        '"Standard (Multi-Disk) Deployment>Install - fresh install, wipes everything (including local backups)"'
    }
    Set-GrubDefaultAndTimeout -DefaultLabel $newDefault -Timeout $GrubTimeout

    Write-Log "Configuring Kickstart file..." 'Info'
    Set-KeyboardLayout -FilePath "$CFGname" -Layout $KeyboardLayout
    Set-Timezone -FilePath "$CFGname" -TimezoneValue $Timezone

    if ($UseDHCP) {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -UseDHCP:$true -EnableIPv6 $EnableIPv6
    } else {
        Set-NetworkConfiguration -FilePath "$CFGname" -Hostname $Hostname -StaticIP $StaticIP -Subnet $Subnet -Gateway $Gateway -DNSServers $DNSServers -EnableIPv6 $EnableIPv6
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines @("touch /etc/veeam/cockpit_auto_test_disable_init")

    # Custom /etc/hosts entries (all appliance types). Anchored on the same early line
    # as the cockpit touch above: this lands inside the chroot %post right after log()
    # is defined, so /etc/hosts is in place before Veeam Host Manager configuration
    # runs further down -- anything in that later block that resolves a name benefits.
    # Note Add-ContentAfterLine inserts immediately after the anchor, so this block ends
    # up just ABOVE the cockpit touch line injected by the call above. Order is
    # irrelevant here; both are independent one-shot writes.
    if ($HostsEntries.Count -gt 0) {
        Write-Log "Adding $($HostsEntries.Count) custom /etc/hosts entr$(if ($HostsEntries.Count -eq 1) {'y'} else {'ies'})..." 'Info'
        Add-ContentAfterLine -FilePath "$CFGname" -TargetLine "mkdir -p /var/log/veeam/" -NewLines (Get-HostsFileBlock)
    }

    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine 'find /etc/yum.repos.d/ -type f -not -name "*veeam*" -delete' -NewLines (Get-VeeamHostConfigBlock)
    ### 2.6.1 fix - hardened repo secret token not pairing automaticly
    Add-ContentAfterLine -FilePath "$CFGname" -TargetLine '/opt/veeam/hostmanager/veeamhostmanager --apply_init_config /etc/veeam/vbr_init.cfg' -NewLines ('export VEEAM_SECRETTOKEN="000000" && /opt/veeam/deployment/veeamdeploymentsvc --start-pairing --timeout -1')
    #####
    #Optional Modifications 
    #####

    #####
    #SSh modifications for DEBUG mode
    #####
    if ($Debug) {
        Set-DebugSSHModifications -FilePath "$CFGname"
    }

    ConvertTo-LFLineEnding -Files @($CFGname, "grub.cfg")

    if(-not $CFGOnly){
        Invoke-ISOCommit -TargetISO $isoInfo.TargetISO -KickstartName $CFGname
    }

    return $isoInfo
}

#endregion

#region Seed ISO Functions (cloud-init, default mode)

# Boolean keys converted with ConvertTo-StrictBoolean in seed mode. The answer file
# needs real JSON booleans; the legacy flow keeps the text values untouched.
$script:SeedBooleanKeys = @(
    'UseDHCP', 'VeeamAdminIsMfaEnabled', 'VeeamAdminIsTempPassword',
    'VeeamSoIsEnabled', 'VeeamSoIsMfaEnabled', 'VeeamSoIsTempPassword',
    'NtpRunSync', 'NtpStrict', 'HighAvailabilityEnabled', 'ExternalManagersInstallationEnabled',
    'LicenseVBRTune', 'VIASingleDisk'
)

function Set-SeedModeDefault {
    # Seed mode never inherits the legacy defaults for secrets or network values:
    # those include a published password, MFA key and recovery token, and a lab IP.
    # Only keys ABSENT from the JSON are replaced.
    param([Parameter(Mandatory)][PSCustomObject]$Config)

    $seedDefaults = [ordered]@{
        Hostname                            = ""
        VeeamAdminPassword                  = ""
        VeeamAdminMfaSecretKey              = ""
        VeeamSoPassword                     = ""
        VeeamSoMfaSecretKey                 = ""
        VeeamSoRecoveryToken                = ""
        DomainAddress                       = ""
        DomainOneTimePassword               = ""
        DomainKerberosTicketBase64          = ""
        DomainComputerOU                    = ""
        UseDHCP                             = $true
        StaticIP                            = ""
        Subnet                              = ""
        Gateway                             = ""
        MacAddress                          = ""
        InterfaceName                       = ""
        DNSServers                          = @()
        NtpServer                           = @()
        InstallMode                         = "install"
        Users                               = @()
        LicenseFile                         = ""
        VeeamAdminIsMfaEnabled              = $true
        VeeamAdminIsTempPassword            = $false
        VeeamSoIsEnabled                    = $true
        VeeamSoIsMfaEnabled                 = $true
        VeeamSoIsTempPassword               = $false
        NtpRunSync                          = $false
        NtpStrict                           = $true
        HighAvailabilityEnabled             = $false
        ExternalManagersInstallationEnabled = $false
        LicenseVBRTune                      = $false
        VIASingleDisk                       = $false
        HighAvailabilityTimeout             = 28800   # Veeam default (8 h)
        ExternalManagersInstallationTimeout = 1800    # Veeam default (30 min)
        Timezone                            = ""      # 2.11: absent = no cloud-init key (not Europe/Paris)
        HostsEntries                        = @()
    }
    $present = @($Config.PSObject.Properties.Name)
    foreach ($name in $seedDefaults.Keys) {
        if ($name -notin $present) {
            Set-Variable -Name $name -Value $seedDefaults[$name] -Scope Script
        }
    }
    # Derived only from a well-formed hostname, so a bad Hostname is reported by its own
    # check (Test-SeedInput) instead of as a bad SeedISO.
    if ('SeedISO' -notin $present -and [string]$script:Hostname -match '\A[A-Za-z0-9-]{1,63}\z') {
        $script:SeedISO = "$($script:Hostname)_seed.iso"
    }

    foreach ($name in $script:SeedBooleanKeys) {
        $value = Get-Variable -Name $name -Scope Script -ValueOnly
        Set-Variable -Name $name -Scope Script -Value (ConvertTo-StrictBoolean -Name $name -Value $value)
    }

    foreach ($name in 'HighAvailabilityTimeout', 'ExternalManagersInstallationTimeout') {
        $value = Get-Variable -Name $name -Scope Script -ValueOnly
        if ($value -is [string] -and $value -match '\A\d+\z') { $value = [int64]$value }
        if (-not ($value -is [int] -or $value -is [int64] -or $value -is [long])) {
            throw "$name must be a whole number of seconds."
        }
        Set-Variable -Name $name -Scope Script -Value ([int64]$value)
    }

    foreach ($name in 'DNSServers', 'NtpServer', 'Users') {
        $value = Get-Variable -Name $name -Scope Script -ValueOnly
        if ($null -eq $value) { $value = @() }
        elseif ($value -isnot [array]) { $value = @($value) }
        if ($name -ne 'Users') { $value = @($value | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_) }) }
        Set-Variable -Name $name -Scope Script -Value $value
    }

    Write-Log "Seed-mode defaults applied" 'Info'
}

function ConvertTo-PrefixLength {
    # 255.255.255.0 -> 24. A mask with a 0 bit followed by a 1 bit is rejected.
    param([Parameter(Mandatory)][string]$Mask)

    if ($Mask -notmatch '\A\d{1,3}(\.\d{1,3}){3}\z') { throw "Subnet must be a dotted mask such as 255.255.255.0." }
    $bits = ''
    foreach ($octet in $Mask.Split('.')) {
        $n = [int]$octet
        if ($n -gt 255) { throw "Subnet must be a dotted mask such as 255.255.255.0." }
        $bits += [Convert]::ToString($n, 2).PadLeft(8, '0')
    }
    if ($bits -notmatch '\A1*0*\z') { throw "Subnet is not a contiguous mask (all 1 bits must come before the 0 bits)." }
    $prefix = $bits.IndexOf('0') -lt 0 ? 32 : $bits.IndexOf('0')
    if ($prefix -lt 1) { throw "Subnet 0.0.0.0 is not a usable mask." }
    return $prefix
}

function Test-IPv4Address {
    # [ipaddress]::TryParse alone accepts IPv6, short forms such as "10" (0.0.0.10) and
    # leading zeros read as octal ("010" = 8). Octets: 0-255, no leading zero.
    param([string]$Value)
    $octet = '(25[0-5]|2[0-4]\d|1\d\d|[1-9]?\d)'
    if ([string]::IsNullOrWhiteSpace($Value) -or $Value -notmatch "\A$octet(\.$octet){3}\z") { return $false }
    $parsed = [ipaddress]::None
    if (-not [ipaddress]::TryParse($Value, [ref]$parsed)) { return $false }
    return $parsed.AddressFamily -eq [System.Net.Sockets.AddressFamily]::InterNetwork
}

function ConvertTo-Sha512Crypt {
    # SHA-512 crypt ("$6$"), the algorithm by Ulrich Drepper that glibc and libxcrypt
    # use for /etc/shadow. Default 5000 rounds, so no "rounds=" field. The password is
    # hashed as UTF-8, the bytes PAM checks at login. -Salt is only used by the tests:
    # by default a random 16-character salt is drawn. Same output as
    # "openssl passwd -6 -salt <salt> <password>".
    param(
        [Parameter(Mandatory)][string]$Password,
        [string]$Salt
    )
    $itoa = './0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz'
    if ([string]::IsNullOrEmpty($Salt)) {
        $Salt = -join (1..16 | ForEach-Object { $itoa[[System.Security.Cryptography.RandomNumberGenerator]::GetInt32(64)] })
    }
    if ($Salt.Length -gt 16) { $Salt = $Salt.Substring(0, 16) }

    $p = [System.Text.Encoding]::UTF8.GetBytes($Password)
    $s = [System.Text.Encoding]::UTF8.GetBytes($Salt)
    $ctx = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA512)
    try {
        # Digest B = H(password, salt, password)
        $ctx.AppendData($p); $ctx.AppendData($s); $ctx.AppendData($p)
        $b = $ctx.GetHashAndReset()

        # Digest A = H(password, salt, B repeated to the password length, then one
        # block per bit of the password length: B for a 1 bit, password for a 0 bit)
        $ctx.AppendData($p); $ctx.AppendData($s)
        for ($n = $p.Length; $n -gt 64; $n -= 64) { $ctx.AppendData($b) }
        $ctx.AppendData($b, 0, $n)
        for ($n = $p.Length; $n -gt 0; $n = $n -shr 1) {
            if ($n -band 1) { $ctx.AppendData($b) } else { $ctx.AppendData($p) }
        }
        $a = $ctx.GetHashAndReset()

        # P sequence: H(password repeated length times), cut to the password length
        for ($i = 0; $i -lt $p.Length; $i++) { $ctx.AppendData($p) }
        $dp = $ctx.GetHashAndReset()
        $pSeq = [byte[]]::new($p.Length)
        for ($i = 0; $i -lt $p.Length; $i++) { $pSeq[$i] = $dp[$i % 64] }

        # S sequence: H(salt repeated 16 + A[0] times), cut to the salt length
        for ($i = 0; $i -lt 16 + $a[0]; $i++) { $ctx.AppendData($s) }
        $ds = $ctx.GetHashAndReset()
        $sSeq = [byte[]]::new($s.Length)
        for ($i = 0; $i -lt $s.Length; $i++) { $sSeq[$i] = $ds[$i % 64] }

        # 5000 rounds
        $c = $a
        for ($r = 0; $r -lt 5000; $r++) {
            if ($r -band 1) { $ctx.AppendData($pSeq) } else { $ctx.AppendData($c) }
            if ($r % 3) { $ctx.AppendData($sSeq) }
            if ($r % 7) { $ctx.AppendData($pSeq) }
            if ($r -band 1) { $ctx.AppendData($c) } else { $ctx.AppendData($pSeq) }
            $c = $ctx.GetHashAndReset()
        }
    }
    finally { $ctx.Dispose() }

    # crypt base64: bytes taken in this fixed order, 3 at a time, 6 bits per character
    # (least significant first); the last byte gives 2 characters. 86 characters.
    $order = @(0, 21, 42, 22, 43, 1, 44, 2, 23, 3, 24, 45, 25, 46, 4, 47, 5, 26, 6, 27, 48,
               28, 49, 7, 50, 8, 29, 9, 30, 51, 31, 52, 10, 53, 11, 32, 12, 33, 54, 34, 55, 13,
               56, 14, 35, 15, 36, 57, 37, 58, 16, 59, 17, 38, 18, 39, 60, 40, 61, 19, 62, 20, 41)
    $sb = [System.Text.StringBuilder]::new()
    for ($i = 0; $i -lt $order.Count; $i += 3) {
        $w = ([int]$c[$order[$i]] -shl 16) -bor ([int]$c[$order[$i + 1]] -shl 8) -bor [int]$c[$order[$i + 2]]
        for ($k = 0; $k -lt 4; $k++) { [void]$sb.Append($itoa[$w -band 0x3f]); $w = $w -shr 6 }
    }
    $w = [int]$c[63]
    for ($k = 0; $k -lt 2; $k++) { [void]$sb.Append($itoa[$w -band 0x3f]); $w = $w -shr 6 }
    return '$6$' + $Salt + '$' + $sb.ToString()
}

function Test-SeedPassword {
    # Veeam 13.2 password policy. Classes: upper A-Z, lower a-z, digit 0-9, special = anything else.
    param([Parameter(Mandatory)][string]$Key, [string]$Value)

    $rule = "Veeam password rule: at least 15 characters, one upper case, one lower case, one digit, one special character, no more than 4 consecutive characters of the same class"
    if ($Value -match '[\x00-\x1F\x7F-\x9F]') { throw "$Key contains a control character, which would break the cloud-init user-data." }
    if ($Value.Length -lt 15) { throw "$Key does not meet the $rule (too short)." }
    if ($Value -cnotmatch '[A-Z]') { throw "$Key does not meet the $rule (no upper case)." }
    if ($Value -cnotmatch '[a-z]') { throw "$Key does not meet the $rule (no lower case)." }
    if ($Value -notmatch '[0-9]') { throw "$Key does not meet the $rule (no digit)." }
    if ($Value -cnotmatch '[^A-Za-z0-9]') { throw "$Key does not meet the $rule (no special character)." }

    $run = 0; $prev = ''
    foreach ($ch in $Value.ToCharArray()) {
        $class = if ($ch -cmatch '[A-Z]') { 'U' } elseif ($ch -cmatch '[a-z]') { 'L' } elseif ($ch -match '[0-9]') { 'D' } else { 'S' }
        if ($class -eq $prev) { $run++ } else { $run = 1; $prev = $class }
        if ($run -gt 4) { throw "$Key does not meet the $rule (more than 4 consecutive characters of the same class)." }
    }
}

function Test-SeedInput {
    # Pre-write checks for seed mode (see docs/designs/cloud-init-seed-iso.md, "Pre-write checks").
    # Messages name the key and the rule, never the value.
    param([Parameter(Mandatory)][PSCustomObject]$Config)

    $present = @($Config.PSObject.Properties.Name)
    $isVsa = $ApplianceType -eq 'VSA'

    # 0. Removed keys: the script hashes every password itself. Failing (not just the
    #    unknown-key warning) stops a hash written as the password from being hashed
    #    again, which would lock the account.
    $removed = @('VeeamAdminIsPasswordCrypted', 'VeeamSoIsPasswordCrypted') | Where-Object { $_ -in $present }
    if (@($removed).Count -gt 0) {
        throw "$($removed -join ', ') is not supported: write the password in cleartext, the script hashes every password itself."
    }

    # 1. Required keys
    foreach ($name in 'VeeamAdminPassword', 'Hostname') {
        $value = Get-Variable -Name $name -Scope Script -ValueOnly
        if ($name -notin $present -or [string]::IsNullOrWhiteSpace([string]$value)) {
            throw "$name is required in seed mode."
        }
    }

    # 2. ApplianceType rules
    if ($isVsa -and $VIASingleDisk) {
        throw "VIASingleDisk=true is only supported for ApplianceType='VIA', 'VIAiscsi', or 'VIAHR'. Current ApplianceType is 'VSA'."
    }
    if (-not $isVsa) {
        $vsaOnly = [ordered]@{
            HighAvailabilityEnabled             = $HighAvailabilityEnabled
            ExternalManagersInstallationEnabled = $ExternalManagersInstallationEnabled
            LicenseVBRTune                      = $LicenseVBRTune
        }
        foreach ($pair in $vsaOnly.GetEnumerator()) {
            if ($pair.Value) { throw "$($pair.Key)=true is only supported for ApplianceType='VSA'. Current ApplianceType is '$ApplianceType'." }
        }
        if (-not [string]::IsNullOrWhiteSpace($DomainAddress)) {
            throw "DomainAddress (domain join) is only supported for ApplianceType='VSA'. Current ApplianceType is '$ApplianceType'."
        }
    }

    # 3. Licence file
    if ($LicenseVBRTune) {
        if ([string]::IsNullOrWhiteSpace($LicenseFile)) { throw "LicenseVBRTune=true requires LicenseFile." }
        if ($LicenseFile -match '[\\/]' -or $LicenseFile -match '\.\.') {
            throw "LicenseFile must be a plain file name inside the 'license' folder (no '/', '\' or '..')."
        }
        if (-not (Test-Path -LiteralPath (Join-Path 'license' $LicenseFile) -PathType Leaf)) {
            throw "LicenseVBRTune=true but the licence file was not found in the 'license' folder (key LicenseFile)."
        }
    }

    # 4. Hostname: RFC 1123 label; 15 characters with a domain join (NetBIOS limit)
    if ($Hostname -notmatch '\A[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?\z') {
        throw "Hostname must be a single DNS label: letters, digits and hyphens, 1 to 63 characters, not starting or ending with a hyphen."
    }
    if (-not [string]::IsNullOrWhiteSpace($DomainAddress) -and $Hostname.Length -gt 15) {
        throw "Hostname must be 15 characters or fewer when DomainAddress is set (Veeam domain join rule)."
    }

    # 5. SeedISO: plain file name in the working directory, not already present
    if ($SeedISO -notmatch '\A[A-Za-z0-9._-]+\.iso\z' -or $SeedISO -match '\.\.') {
        throw "SeedISO must be a plain file name ending in .iso (letters, digits, '.', '_', '-'), with no folder."
    }
    if (Test-Path -LiteralPath $SeedISO) {
        throw "SeedISO '$SeedISO' already exists in the working directory. Delete it first (an old seed ISO contains cleartext secrets) or choose another SeedISO name."
    }

    # 6. InstallMode
    if ($InstallMode -cnotin @('install', 'reinstall', 'none')) {
        throw "InstallMode must be 'install', 'reinstall' or 'none'."
    }

    # 7a. Seed mode defaults UseDHCP to true (legacy: false). A JSON that sets static
    #     network keys without UseDHCP is a migrated legacy file: fail instead of
    #     silently ignoring its static IP.
    $staticKeys = @('StaticIP', 'Subnet', 'Gateway', 'MacAddress', 'InterfaceName') | Where-Object { $_ -in $present }
    if ('UseDHCP' -notin $present -and @($staticKeys).Count -gt 0) {
        throw "UseDHCP is not set but $($staticKeys -join ', ') is present. Seed mode defaults to DHCP: set `"UseDHCP`": false to use the static IP, or `"UseDHCP`": true to ignore it."
    }

    # 7. Static network. An invalid network-config makes the appliance fall back to DHCP
    #    WITHOUT an error, so these checks are the only place a typo can be caught.
    if (-not $UseDHCP) {
        foreach ($name in 'StaticIP', 'Subnet', 'Gateway') {
            if ([string]::IsNullOrWhiteSpace((Get-Variable -Name $name -Scope Script -ValueOnly))) {
                throw "$name is required when UseDHCP is false."
            }
        }
        # The adapter that gets the static IP: by MAC (Veeam's documented format) or,
        # experimental, by Linux interface name when the MAC is not known in advance.
        $hasMac = -not [string]::IsNullOrWhiteSpace($MacAddress)
        $hasName = -not [string]::IsNullOrWhiteSpace($InterfaceName)
        if ($hasMac -and $hasName) { throw "Set MacAddress or InterfaceName, not both." }
        if (-not $hasMac -and -not $hasName) {
            throw "MacAddress (or, experimental, InterfaceName) is required when UseDHCP is false."
        }
        if (@($DNSServers).Count -eq 0) { throw "DNSServers needs at least one entry when UseDHCP is false." }
        foreach ($name in 'StaticIP', 'Gateway') {
            if (-not (Test-IPv4Address (Get-Variable -Name $name -Scope Script -ValueOnly))) { throw "$name is not a valid IPv4 address." }
        }
        $i = 0
        foreach ($dns in @($DNSServers)) {
            if (-not (Test-IPv4Address ([string]$dns))) { throw "DNSServers[$i] is not a valid IPv4 address." }
            $i++
        }
        $prefix = ConvertTo-PrefixLength -Mask $Subnet
        $mask = [uint32]0; if ($prefix -gt 0) { $mask = [uint32]::MaxValue -shl (32 - $prefix) }
        $toUInt = { param($ip) $b = ([ipaddress]$ip).GetAddressBytes(); [Array]::Reverse($b); [BitConverter]::ToUInt32($b, 0) }
        if (((& $toUInt $StaticIP) -band $mask) -ne ((& $toUInt $Gateway) -band $mask)) {
            throw "Gateway is not inside the StaticIP/Subnet network."
        }
        if ($StaticIP -eq $Gateway) { throw "Gateway must differ from StaticIP." }
        if ($prefix -le 30) {
            $hostBits = (& $toUInt $StaticIP) -band (-bnot $mask)
            if ($hostBits -eq 0 -or $hostBits -eq ((-bnot $mask) -band [uint32]::MaxValue)) {
                throw "StaticIP is the network or broadcast address of its subnet."
            }
        }
        if ($hasMac -and $MacAddress -notmatch '\A([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}\z') {
            throw "MacAddress must be six hexadecimal pairs separated by ':' (for example 00:50:56:00:00:01)."
        }
        # Linux interface names: at most 15 characters (IFNAMSIZ). The name is also a YAML
        # key in network-config, so only plain characters are allowed.
        if ($hasName -and ($InterfaceName -isnot [string] -or $InterfaceName -notmatch '\A[A-Za-z0-9._-]{1,15}\z' -or $InterfaceName -in @('.', '..'))) {
            throw "InterfaceName must be 1 to 15 characters: letters, digits, '.', '_' or '-' (for example eth0 or ens192)."
        }
    }

    # Accounts: veeamadmin, veeamso (when enabled), then each Users[] entry.
    $accounts = [System.Collections.Generic.List[object]]::new()
    $accounts.Add(@{ Key = 'VeeamAdminPassword'; Password = $VeeamAdminPassword
                     MfaKey = $VeeamAdminMfaSecretKey; MfaKeyName = 'VeeamAdminMfaSecretKey'; Temp = $VeeamAdminIsTempPassword })
    if ($VeeamSoIsEnabled) {
        $accounts.Add(@{ Key = 'VeeamSoPassword'; Password = $VeeamSoPassword
                         MfaKey = $VeeamSoMfaSecretKey; MfaKeyName = 'VeeamSoMfaSecretKey'; Temp = $VeeamSoIsTempPassword })
    }

    # 14. Users[] structure (run before the password checks, which read these fields)
    $userRoles = if ($isVsa) { @('Host Administrator', 'Security Officer', 'User', 'Service Account') } else { @('Host Administrator', 'Security Officer', 'User') }
    $names = @()
    $u = 0
    foreach ($user in @($Users)) {
        $at = "Users[$u]"
        if ($user -isnot [System.Management.Automation.PSCustomObject]) { throw "$at must be an object." }
        $props = @($user.PSObject.Properties.Name)
        foreach ($req in 'name', 'password', 'role') {
            if ($req -notin $props -or [string]::IsNullOrWhiteSpace([string]$user.$req)) { throw "$at.$req is required." }
        }
        if ('isPasswordCrypted' -in $props) {
            throw "$at.isPasswordCrypted is not accepted: write the password in cleartext, the script hashes every password itself."
        }
        foreach ($b in 'isTempPassword', 'isMfaEnabled') {
            if ($b -in $props -and $user.$b -isnot [bool]) { throw "$at.$b must be a JSON boolean (true/false)." }
        }
        if ($user.name -in @('veeamadmin', 'veeamso')) { throw "$at.name cannot be veeamadmin or veeamso." }
        if ($user.name -in $names) { throw "$at.name is used by another entry in Users." }
        $names += $user.name
        if ($user.role -cnotin $userRoles) { throw "$at.role must be one of: $($userRoles -join ', ') (for ApplianceType '$ApplianceType')." }
        if ($user.role -eq 'Security Officer' -and -not $VeeamSoIsEnabled) { throw "$at.role 'Security Officer' requires VeeamSoIsEnabled=true." }
        $mfaRole = $user.role -in @('Host Administrator', 'Security Officer')
        if (-not $mfaRole -and ('isMfaEnabled' -in $props -or 'mfaSecretKey' -in $props)) {
            throw "$at.isMfaEnabled and $at.mfaSecretKey are only allowed for the Host Administrator and Security Officer roles."
        }
        if ($user.role -eq 'Security Officer' -and 'isMfaEnabled' -in $props -and $user.isMfaEnabled -eq $false) {
            throw "$at.isMfaEnabled cannot be false for a Security Officer."
        }
        # Users default to isTempPassword=true, which forbids an MFA secret key.
        $temp = if ('isTempPassword' -in $props) { $user.isTempPassword } else { $user.role -ne 'Service Account' }
        if ('vbrRoles' -in $props) {
            if (-not $isVsa) { throw "$at.vbrRoles is only supported for ApplianceType='VSA'." }
            if ($user.role -notin @('Host Administrator', 'User')) { throw "$at.vbrRoles is only allowed for the Host Administrator and User roles." }
            if ($user.role -eq 'Host Administrator' -and @($user.vbrRoles | Where-Object { $_ -ne 'Backup Administrator' }).Count -gt 0) {
                throw "$at.vbrRoles can only contain 'Backup Administrator' for a Host Administrator."
            }
        }
        if ('apiKeys' -in $props) {
            if ($user.role -ne 'Host Administrator') { throw "$at.apiKeys is only allowed for the Host Administrator role." }
            $k = 0
            foreach ($key in @($user.apiKeys)) {
                if ($key -isnot [System.Management.Automation.PSCustomObject]) { throw "$at.apiKeys[$k] must be an object." }
                foreach ($req in 'value', 'name', 'scopes', 'validForDays') {
                    if ($req -notin @($key.PSObject.Properties.Name)) { throw "$at.apiKeys[$k].$req is required." }
                }
                $k++
            }
        }
        $accounts.Add(@{ Key = "$at.password"; Password = [string]$user.password
                         MfaKey = $(if ('mfaSecretKey' -in $props) { [string]$user.mfaSecretKey } else { '' })
                         MfaKeyName = "$at.mfaSecretKey"; Temp = $temp })
        $u++
    }

    # 8. Passwords (checked in cleartext, hashed later by Get-AnswerFileObject) and 9. MFA secret keys
    $seen = @{}
    foreach ($acc in $accounts) {
        if ($acc.Temp -and [string]::IsNullOrEmpty($acc.Password)) {
            throw "$($acc.Key) is required when its isTempPassword is true (Veeam rule)."
        }
        if (-not [string]::IsNullOrEmpty($acc.Password)) {
            # A pasted crypt hash often passes the policy (long, every class) and would
            # be hashed again, locking the account.
            if ($acc.Password -match '\A\$(1|2[abxy]?|5|6|7|y|gy)\$') {
                throw "$($acc.Key) looks like a crypt hash: write the cleartext password, the script hashes it."
            }
            Test-SeedPassword -Key $acc.Key -Value $acc.Password
            if ($seen.ContainsKey($acc.Password)) { throw "$($acc.Key) is the same as $($seen[$acc.Password]); Veeam requires different passwords." }
            $seen[$acc.Password] = $acc.Key
        }
        if (-not [string]::IsNullOrWhiteSpace($acc.MfaKey)) {
            if ($acc.MfaKey -notmatch '\A[A-Za-z2-7]{16}\z') { throw "$($acc.MfaKeyName) must be 16 Base32 characters (A-Z, 2-7)." }
            if ($acc.Temp) { throw "$($acc.MfaKeyName) cannot be used together with a temporary password (isTempPassword=true)." }
        }
    }

    # 10. Recovery token
    if ($VeeamSoIsEnabled -and -not [string]::IsNullOrWhiteSpace($VeeamSoRecoveryToken)) {
        $g = [guid]::Empty
        if (-not [guid]::TryParseExact($VeeamSoRecoveryToken, 'D', [ref]$g)) {
            throw "VeeamSoRecoveryToken must be a GUID in 8-4-4-4-12 hexadecimal form without braces (New-Guid)."
        }
    }

    # 11. Domain join: an address plus exactly one credential, never an account password
    $otp = -not [string]::IsNullOrWhiteSpace($DomainOneTimePassword)
    $krb = -not [string]::IsNullOrWhiteSpace($DomainKerberosTicketBase64)
    if ([string]::IsNullOrWhiteSpace($DomainAddress)) {
        if ($otp -or $krb -or -not [string]::IsNullOrWhiteSpace($DomainComputerOU)) {
            throw "DomainOneTimePassword, DomainKerberosTicketBase64 and DomainComputerOU require DomainAddress."
        }
    } elseif ($otp -eq $krb) {
        throw "DomainAddress needs exactly one of DomainOneTimePassword or DomainKerberosTicketBase64."
    }

    # 12. Timeouts
    foreach ($name in 'HighAvailabilityTimeout', 'ExternalManagersInstallationTimeout') {
        if ((Get-Variable -Name $name -Scope Script -ValueOnly) -le 0) { throw "$name must be a positive number of seconds." }
    }
    if ($ExternalManagersInstallationTimeout -gt 604800) { throw "ExternalManagersInstallationTimeout must be 604800 seconds (7 days) or less." }

    # 13. Hardened repository without Security Officer: MFA is mandatory for administrators
    if ($ApplianceType -eq 'VIAHR' -and -not $VeeamSoIsEnabled) {
        if (-not $VeeamAdminIsMfaEnabled) { throw "VeeamAdminIsMfaEnabled must be true for ApplianceType 'VIAHR' when VeeamSoIsEnabled is false (Veeam rule)." }
        $u = 0
        foreach ($user in @($Users)) {
            if ($user.role -eq 'Host Administrator' -and 'isMfaEnabled' -in @($user.PSObject.Properties.Name) -and $user.isMfaEnabled -eq $false) {
                throw "Users[$u].isMfaEnabled must be true for ApplianceType 'VIAHR' when VeeamSoIsEnabled is false (Veeam rule)."
            }
            $u++
        }
    }

    Write-Log "Seed input checks passed" 'Info'
}

function Get-AnswerFileObject {
    # Builds the Veeam Host Management answer file (veeamhostmanager-init.cfg) as an
    # ordered hashtable. Mirrors Get-VeeamHostConfigBlock on purpose: that legacy
    # function writes text and must stay byte-identical, this one writes typed JSON.
    $answer = [ordered]@{}
    $isVsa = $ApplianceType -eq 'VSA'

    if (-not $isVsa) {
        $role = [ordered]@{ role = $(if ($ApplianceType -eq 'VIAHR') { 'veeam-lhr' } else { 'vbproxy' }) }
        if ($ApplianceType -eq 'VIAiscsi') { $role.iSCSI = $true }
        $answer.applianceRole = $role
    }

    # Every password is written as a SHA-512 crypt hash (isPasswordCrypted = true), so no
    # account password is readable in the seed ISO. Test-SeedInput already checked the
    # cleartext values against the Veeam policy.
    $admin = [ordered]@{ password = (ConvertTo-Sha512Crypt -Password $VeeamAdminPassword); isPasswordCrypted = $true; isMfaEnabled = $VeeamAdminIsMfaEnabled }
    if (-not [string]::IsNullOrWhiteSpace($VeeamAdminMfaSecretKey)) { $admin.mfaSecretKey = $VeeamAdminMfaSecretKey.ToUpperInvariant() }
    $admin.isTempPassword = $VeeamAdminIsTempPassword
    $answer.veeamadmin = $admin

    if ($VeeamSoIsEnabled) {
        $so = [ordered]@{ isEnabled = $true }
        if (-not [string]::IsNullOrWhiteSpace($VeeamSoPassword)) {
            $so.password = ConvertTo-Sha512Crypt -Password $VeeamSoPassword
            $so.isPasswordCrypted = $true
        }
        $so.isMfaEnabled = $VeeamSoIsMfaEnabled
        if (-not [string]::IsNullOrWhiteSpace($VeeamSoMfaSecretKey)) { $so.mfaSecretKey = $VeeamSoMfaSecretKey.ToUpperInvariant() }
        $so.isTempPassword = $VeeamSoIsTempPassword
        if (-not [string]::IsNullOrWhiteSpace($VeeamSoRecoveryToken)) { $so.recoveryToken = $VeeamSoRecoveryToken }
        $answer.veeamso = $so
    } else {
        $answer.veeamso = [ordered]@{ isEnabled = $false }
    }

    if (@($NtpServer).Count -gt 0) {
        $answer.ntp = [ordered]@{ servers = @($NtpServer); runSync = $NtpRunSync; strict = $NtpStrict }
    }

    if (-not [string]::IsNullOrWhiteSpace($DomainAddress)) {
        $domain = [ordered]@{ address = $DomainAddress }
        if (-not [string]::IsNullOrWhiteSpace($DomainOneTimePassword))      { $domain.oneTimePassword = $DomainOneTimePassword }
        if (-not [string]::IsNullOrWhiteSpace($DomainKerberosTicketBase64)) { $domain.kerberosTicketBase64 = $DomainKerberosTicketBase64 }
        if (-not [string]::IsNullOrWhiteSpace($DomainComputerOU))           { $domain.computerOU = $DomainComputerOU }
        $answer.domain = $domain
    }

    if (@($Users).Count -gt 0) {
        # Copies: the input objects keep the cleartext values the checks used.
        $answer.users = @(foreach ($user in @($Users)) {
            $copy = [ordered]@{}
            foreach ($prop in $user.PSObject.Properties) {
                $copy[$prop.Name] = $prop.Value
                if ($prop.Name -eq 'password') { $copy.isPasswordCrypted = $true }
            }
            $copy.password = ConvertTo-Sha512Crypt -Password ([string]$user.password)
            if ($copy.Contains('mfaSecretKey') -and $copy.mfaSecretKey -is [string]) {
                $copy.mfaSecretKey = $copy.mfaSecretKey.ToUpperInvariant()
            }
            $copy
        })
    }

    if ($isVsa) {
        $answer.highAvailability = [ordered]@{ enabled = $HighAvailabilityEnabled; timeout = $HighAvailabilityTimeout }
        $answer.externalManagersInstallation = [ordered]@{ enabled = $ExternalManagersInstallationEnabled; timeout = $ExternalManagersInstallationTimeout }
        if ($LicenseVBRTune) {
            $bytes = [System.IO.File]::ReadAllBytes((Resolve-Path -LiteralPath (Join-Path 'license' $LicenseFile)).Path)
            $answer.vbrLicense = [ordered]@{ licenseBase64 = [Convert]::ToBase64String($bytes) }
        }
    }

    return $answer
}

function ConvertTo-LFJson {
    # ConvertTo-Json emits the platform newline (CRLF on Windows); the seed files are LF.
    # U+0085, U+2028 and U+2029 are left raw by ConvertTo-Json but are line breaks for
    # the YAML parser of cloud-init: the answer file sits in a YAML literal block of
    # user-data, so a raw one in any string value (a description, a domain field) would
    # end the block. They are written as JSON \u escapes instead (same JSON value).
    param([Parameter(Mandatory)]$InputObject)
    $json = ($InputObject | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"
    return $json.Replace([string][char]0x85, '\u0085').Replace([string][char]0x2028, '\u2028').Replace([string][char]0x2029, '\u2029')
}

function Get-CloudConfigDocument {
    # Builds the cloud-init user-data (LF). The Veeam answer file stays the first
    # write_files item, so with no HostsEntries and no Timezone the output is
    # byte-identical to 2.10.
    #
    # Literal blocks (|): YAML does not interpret quotes, '#', ':' or '$' inside them,
    # so no escaping is needed. Every content line is indented by 6 spaces. The hosts
    # block starts with a fixed marker line, so a user line never sets the block's
    # indentation (entries are trimmed and free of control characters, see
    # Test-ParameterSafety). The markers match the legacy kickstart block.
    param(
        [Parameter(Mandatory)][string]$AnswerJson,
        [AllowEmptyCollection()][string[]]$HostsEntries = @(),
        [AllowEmptyString()][string]$Timezone = ''
    )
    $indent = { param($text) ($text -split "`n" | ForEach-Object { "      $_" }) -join "`n" }
    $lines = @(
        '#cloud-config'
        'write_files:'
        '  - path: /opt/veeam/hostmanager/veeamhostmanager-init.cfg'
        "    permissions: '0600'"
        '    content: |'
        (& $indent $AnswerJson)
    )
    if (@($HostsEntries).Count -gt 0) {
        # No defer: written in the init stage, before the network and Veeam services start.
        # append: true keeps the stock localhost and hostname lines.
        $block = @('# --- autodeploy: custom entries (begin) ---') + $HostsEntries + @('# --- autodeploy: custom entries (end) ---')
        $lines += @(
            '  - path: /etc/hosts'
            '    append: true'
            "    owner: 'root:root'"
            "    permissions: '0644'"
            '    content: |'
            (& $indent ($block -join "`n"))
        )
    }
    if (-not [string]::IsNullOrEmpty($Timezone)) {
        # Single-quoted; Test-TimezoneShape excludes quotes.
        $lines += "timezone: '$Timezone'"
    }
    return ($lines -join "`n") + "`n"
}

function New-SeedFileSet {
    # Returns file name -> content (LF line endings) for the cidata seed ISO.
    param([Parameter(Mandatory)][string]$Timestamp)

    $files = [ordered]@{}

    if ($InstallMode -ne 'none') {
        if ($ApplianceType -eq 'VSA') {
            $files['veeam-vbr-autoinstall.json'] = (ConvertTo-LFJson ([ordered]@{ install_mode = $InstallMode })) + "`n"
        } else {
            $files['veeam-proxy-autoinstall.json'] = (ConvertTo-LFJson ([ordered]@{ install_mode = $InstallMode; is_singledisk = $VIASingleDisk })) + "`n"
        }
    }

    $files['user-data'] = Get-CloudConfigDocument -AnswerJson (ConvertTo-LFJson (Get-AnswerFileObject)) `
        -HostsEntries @($HostsEntries) -Timezone ([string]$Timezone)

    # Single-quoted: a valid hostname such as 12345, true, off or 0x1F is not a string
    # in plain YAML. Hostname cannot contain a quote (RFC 1123 check).
    $files['meta-data'] = "instance-id: '$Hostname-$Timestamp'`nlocal-hostname: '$Hostname'`n"

    if (-not $UseDHCP) {
        $prefix = ConvertTo-PrefixLength -Mask $Subnet
        # By MAC (Veeam's documented format), or by interface name (experimental). With a
        # name, the ethernets key is the name too: renderers that ignore match.name
        # (NetworkManager, sysconfig) use the key as the interface name.
        $adapter = if (-not [string]::IsNullOrWhiteSpace($MacAddress)) {
            @('  nic0:', '    match:', "      macaddress: `"$($MacAddress.ToLowerInvariant())`"")
        } else {
            # Quoted key: names such as 0, 1.5, true or null are not strings in plain YAML.
            @("  `"$InterfaceName`":", '    match:', "      name: `"$InterfaceName`"")
        }
        $files['network-config'] = @(
            'version: 2'
            'ethernets:'
            $adapter
            "    addresses: [$StaticIP/$prefix]"
            '    routes:'
            '      - to: 0.0.0.0/0'
            "        via: $Gateway"
            '    nameservers:'
            "      addresses: [$((@($DNSServers)) -join ', ')]"
        ) -join "`n"
        $files['network-config'] += "`n"
    }

    return $files
}

function Show-SeedSummary {
    param(
        [Parameter(Mandatory)][string]$SeedPath,
        [Parameter(Mandatory)][string[]]$FileNames
    )
    $installIso = if ($ApplianceType -eq 'VSA') { 'Veeam Software Appliance' } else { 'Veeam Infrastructure Appliance' }

    Write-Host "`n==================================================================================================" -ForegroundColor Green
    Write-Host "                                     SEED ISO CREATED" -ForegroundColor Green
    Write-Host "==================================================================================================" -ForegroundColor Green
    Write-Host "Seed ISO       : $SeedPath (volume label cidata)" -ForegroundColor Green
    Write-Host "Appliance Type : $ApplianceType" -ForegroundColor Green
    Write-Host "Files          : $($FileNames -join ', ')" -ForegroundColor Green
    if ($UseDHCP) {
        Write-Host "Network        : DHCP" -ForegroundColor Green
    } else {
        $prefix = ConvertTo-PrefixLength -Mask $Subnet
        if (-not [string]::IsNullOrWhiteSpace($MacAddress)) {
            Write-Host "Network        : $StaticIP/$prefix via $Gateway on MAC $($MacAddress.ToLowerInvariant())" -ForegroundColor Green
            Write-Host "                 If the console shows a DHCP address instead, the MAC address did not match." -ForegroundColor Yellow
        } else {
            Write-Host "Network        : $StaticIP/$prefix via $Gateway on interface $InterfaceName (experimental, no MAC)" -ForegroundColor Green
            Write-Host "                 If the console shows a DHCP address instead, the interface name did not match: set MacAddress." -ForegroundColor Yellow
        }
    }
    if (-not [string]::IsNullOrEmpty([string]$Timezone)) {
        Write-Host "Timezone       : $Timezone (requested via cloud-init, verify in Host Management)" -ForegroundColor Green
    }
    if (@($HostsEntries).Count -gt 0) {
        Write-Host "Hosts entries  : $(@($HostsEntries).Count) appended to /etc/hosts (requested via cloud-init, not checkable remotely)" -ForegroundColor Green
    }
    Write-Host "Requires       : Veeam 13.2.0.193 or later (use LegacyISOPatch for older builds)" -ForegroundColor Yellow
    Write-Host ""
    Write-Host "Deployment steps:" -ForegroundColor Cyan
    if ($InstallMode -eq 'none') {
        Write-Host "  1. Attach the seed ISO to the already installed appliance and boot it from its system disk." -ForegroundColor Cyan
        Write-Host "  2. When the console shows the appliance address, detach the seed ISO and delete the file." -ForegroundColor Cyan
    } elseif ($InstallMode -eq 'reinstall') {
        Write-Host "  1. Attach the $installIso ISO and this seed ISO to two CD/DVD drives." -ForegroundColor Cyan
        Write-Host "  2. Boot ONCE from the $installIso ISO (the disk already holds an appliance): the installer reinstalls without prompts." -ForegroundColor Cyan
        Write-Host "  3. After the reinstall, detach the $installIso ISO (keep the seed) and boot from the system disk." -ForegroundColor Cyan
        Write-Host "     Every boot from the $installIso ISO while the seed is attached reinstalls the appliance again." -ForegroundColor Yellow
        Write-Host "  4. When the console shows the appliance address, detach the seed ISO and delete the file." -ForegroundColor Cyan
    } else {
        Write-Host "  1. Attach the $installIso ISO and this seed ISO to two CD/DVD drives. Boot order: disk first." -ForegroundColor Cyan
        Write-Host "  2. Boot: the installer reads the autoinstall file and installs without prompts." -ForegroundColor Cyan
        Write-Host "  3. After the install, detach the $installIso ISO (keep the seed) and boot from the system disk." -ForegroundColor Cyan
        Write-Host "     Every boot from the $installIso ISO while the seed is attached ERASES THE DISKS." -ForegroundColor Yellow
        Write-Host "  4. When the console shows the appliance address, detach the seed ISO and delete the file." -ForegroundColor Cyan
    }
    Write-Host "Passwords are stored as SHA-512 hashes. MFA keys, the recovery token, API keys, the domain one-time password or Kerberos ticket and the license stay in cleartext: delete the seed ISO after use." -ForegroundColor Yellow
    Write-Host "==================================================================================================" -ForegroundColor Green
}

function Invoke-SeedISO {
    param([Parameter(Mandatory)][PSCustomObject]$Config)

    Write-Log "=================================================================================================="
    Write-Log "                         SEED ISO WORKFLOW - CLOUD-INIT ($ApplianceType)"
    Write-Log "=================================================================================================="

    if (-not (Test-Prerequisites -Seed)) {
        throw "Prerequisites check failed. Please resolve the issues above."
    }
    Test-SeedInput -Config $Config

    $timestamp = Get-Date -Format 'yyyyMMddHHmmss'
    $staging = ".seed-$Hostname-$timestamp"
    $xorrisoStarted = $false
    $succeeded = $false
    try {
        $files = New-SeedFileSet -Timestamp $timestamp
        New-Item -ItemType Directory -Path $staging | Out-Null
        foreach ($name in $files.Keys) {
            # Set-Content resolves relative paths against $PWD, the folder xorriso also uses.
            Set-Content -LiteralPath (Join-Path $staging $name) -Value $files[$name] -NoNewline -Encoding utf8NoBOM
        }
        Write-Log "Passwords hashed (SHA-512 crypt)" 'Info'
        Write-Log "Seed files staged: $($files.Keys -join ', ')" 'Info'

        $xorrisoStarted = $true
        # The staging folder is the single path argument, so its files land at the ISO root.
        $cmdArgs = @('-as', 'mkisofs', '-output', $SeedISO, '-volid', 'cidata', '-joliet', '-rock', $staging)
        if (-not (Invoke-Xorriso -Arguments $cmdArgs -Description "Build cidata seed ISO")) {
            throw "Failed to build the seed ISO with xorriso."
        }
        if (-not (Test-Path -LiteralPath $SeedISO)) {
            throw "xorriso reported success but $SeedISO was not created."
        }
        $succeeded = $true
    }
    finally {
        if (Test-Path -LiteralPath $staging) {
            Remove-Item -LiteralPath $staging -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $staging) {
                Write-Log "Could not delete the staging folder $staging. It contains secrets (MFA keys, the recovery token, API keys, the domain one-time password or Kerberos ticket and the license): delete it manually." 'Warn'
            }
        }
        if (-not $succeeded -and $xorrisoStarted -and (Test-Path -LiteralPath $SeedISO)) {
            # Cannot be an older file: Test-SeedInput refuses an existing SeedISO.
            Remove-Item -LiteralPath $SeedISO -Force -ErrorAction SilentlyContinue
        }
    }

    Show-SeedSummary -SeedPath (Resolve-Path -LiteralPath $SeedISO).Path -FileNames @($files.Keys)
}

#endregion

#region Main Script Entry Point

try {
    $logFile = "ISO_Customization_$(Get-Date -Format 'yyyyMMdd_HHmmss').log"
    Start-Transcript -Path $logFile -Append

    Write-Log "=================================================================================================="
    Write-Log "Veeam ISO Customization Script - Version 2.12"
    Write-Log "=================================================================================================="

    # JSON-ONLY MODE: defaults first, JSON wins for any key it defines.
    Set-DefaultParameter
    $jsonConfig = Import-JSONConfig -ConfigFilePath $ConfigFile
    Update-ParametersFromJSON -Config $jsonConfig
    $script:LegacyISOPatch = ConvertTo-StrictBoolean -Name 'LegacyISOPatch' -Value $LegacyISOPatch
    # Before Test-ParameterSafety: a seed JSON that still carries SourceISO gets the
    # mode message, not a character error on SourceISO.
    Test-ModeKeys -Config $jsonConfig
    if (-not $script:LegacyISOPatch) {
        Set-SeedModeDefault -Config $jsonConfig
    }
    Test-ParameterSafety
    Test-HostsEntryShape
    Test-TimezoneShape -Value ([string]$Timezone) -Strict:(-not $script:LegacyISOPatch)
    Write-Log "Configuration loaded from JSON file: $ConfigFile" 'Info'

    # Post-load validation (ValidateSet was on the param block, now gone).
    $validApplianceTypes = @('VSA', 'VIA', 'VIAiscsi', 'VIAHR')
    if ($ApplianceType -notin $validApplianceTypes) {
        throw "Invalid ApplianceType '$ApplianceType' in JSON. Must be one of: $($validApplianceTypes -join ', ')"
    }

    Write-Log "Selected Appliance Type: $ApplianceType" 'Info'

    # Decide how xorriso is launched on this platform before any workflow
    # calls Invoke-Xorriso. Every appliance type passes through here.
    Resolve-XorrisoInvoker

    if (-not $script:LegacyISOPatch) {
        Invoke-SeedISO -Config $jsonConfig
        Write-Log "Script execution completed successfully" 'Info'
        return
    }

    Write-Log "LegacyISOPatch=true: patched-ISO flow" 'Info'
    switch ($ApplianceType) {
        "VSA" {
            Write-Log "Invoking VSA (Veeam Software Appliance) workflow..." 'Info'
            $resultISO = Invoke-VSA
        }
        "VIA" {
            Write-Log "Invoking Veeam Infrastructure Appliance workflow..." 'Info'
            $resultISO = Invoke-VIA
        }
        "VIAiscsi" {
            Write-Log "Invoking Veeam Infrastructure Appliance (iSCSI / NVMe-TCP proxy) workflow..." 'Info'
            $resultISO = Invoke-VIAiscsi
        }
        "VIAHR" {
            Write-Log "Invoking Veeam Hardened Repository workflow..." 'Info'
            $resultISO = Invoke-VIAHR
        }
    }

    # Unified success + cleanup (replaces the 4 duplicated blocks that previously
    # lived at the end of each Invoke-* function).
    Show-SuccessSummary -ISOInfo $resultISO
    Remove-TempCfgFile

    Write-Log "Script execution completed successfully" 'Info'

} catch {
    Write-Log "Script failed: $($_.Exception.Message)" 'Error'

    Write-Host "`n==================================================================================================" -ForegroundColor Red
    Write-Host "                                        FAILURE!" -ForegroundColor Red
    Write-Host "==================================================================================================" -ForegroundColor Red
    Write-Host "Error: $($_.Exception.Message)" -ForegroundColor Red
    Write-Host "Check log file: $logFile" -ForegroundColor Red
    Write-Host "==================================================================================================" -ForegroundColor Red

    # Type-strict ("true" -eq $true is also true): if the run failed before LegacyISOPatch was converted it may still
    # hold a string, and in seed mode this would delete a grub.cfg left by an earlier
    # legacy CFGOnly run in the same folder.
    if ($script:LegacyISOPatch -is [bool] -and $script:LegacyISOPatch) {
        Remove-TempCfgFile
    }

    if ($isoInfo -and -not $isoInfo.IsInPlace -and (Test-Path $isoInfo.TargetISO -ErrorAction SilentlyContinue)) {
        Write-Log "Cleaning up failed working copy" 'Info'
        Remove-Item $isoInfo.TargetISO -Force -ErrorAction SilentlyContinue
    }

    exit 1
} finally {
    Stop-Transcript -ErrorAction SilentlyContinue
}

#endregion

# End of script