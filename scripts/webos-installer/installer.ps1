#Requires -Version 5.1
<#
  Installateur Onyx pour les téléviseurs LG (webOS), pour les proches qui
  l'installent avant la sortie sur le LG Content Store (docs/webos.md).

  Il refait, sans Node ni outils webOS, ce que font ares-novacom --getkey,
  ares-install et ares-launch, avec le client OpenSSH livré avec Windows :
  - la clé de développeur vient du Key Server de la télé (port 9991),
    chiffrée par la passphrase qu'affiche l'app Developer Mode ;
  - le paquet passe par SSH (port 9922, utilisateur prisoner), puis par
    l'installeur de webOS (luna://com.webos.appInstallService/dev/install).

  Le paquet est le .ipk posé à côté de ce script s'il y en a un, sinon celui
  de la dernière Release GitHub. serveur.txt, à côté, préremplit l'adresse
  du serveur Onyx que le lanceur ouvrira.

  Lancé par « Installer Onyx sur la TV LG.bat ». Voir LISEZ-MOI.txt.
#>
param(
    # Dossier où enregistrer une capture de chaque page, puis quitter
    # (vérification de l'interface sans télé).
    [string]$Snapshot
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
# Net sur les écrans à 125 % ou 150 % : la fenêtre se met à l'échelle
# (AutoScaleMode Dpi) au lieu d'être agrandie floue par Windows.
try {
    Add-Type -Namespace OnyxTv -Name Dpi -MemberDefinition '[DllImport("user32.dll")] public static extern bool SetProcessDPIAware();'
    [void][OnyxTv.Dpi]::SetProcessDPIAware()
} catch { }
[System.Windows.Forms.Application]::EnableVisualStyles()
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$AppId = 'com.tsuky.onyx'
$Repo = 'Tsuky44/onyx'
$TvSshPort = 9922
$TvKeyPort = 9991
$TvUser = 'prisoner'
$RemoteTemp = '/media/developer/temp'
$Here = $PSScriptRoot
$DataDir = Join-Path $env:LOCALAPPDATA 'OnyxTV'
$KeyPath = Join-Path $DataDir 'tv.key'
$ConfigPath = Join-Path $DataDir 'tv.json'
$KnownHosts = Join-Path $DataDir 'known_hosts'
$LogPath = Join-Path $DataDir 'installer.log'
New-Item -ItemType Directory -Force -Path $DataDir | Out-Null
# Une télé réinitialisée change de clé d'hôte : on ne garde pas l'ancienne.
Remove-Item $KnownHosts -Force -ErrorAction SilentlyContinue

# ---------------------------------------------------------------------------
# Textes (FR / EN)
# ---------------------------------------------------------------------------

$IsFrench = [Globalization.CultureInfo]::CurrentUICulture.TwoLetterISOLanguageName -eq 'fr' -or
    (Get-Culture).TwoLetterISOLanguageName -eq 'fr'

$S = if ($IsFrench) { @{
    Title         = 'Installer Onyx sur une TV LG'
    Steps         = @('Préparer la télé', 'Choisir la télé', 'Connexion', 'Installation', 'Terminé')
    Back          = 'Retour'
    Next          = 'Suivant'
    Close         = 'Fermer'
    PrepTitle     = 'Passer la télé en mode développeur'
    PrepIntro     = 'Tant qu''Onyx n''est pas sur le LG Content Store, il s''installe en mode développeur. À faire une seule fois :'
    PrepSteps     = @(
        '1.  Sur ce PC, crée un compte gratuit sur le site LG Developer (bouton ci-dessous, puis « Sign In » > « Create Account »).',
        '2.  Sur la télé, ouvre le LG Content Store, cherche « Developer Mode » et installe cette app.',
        '3.  Ouvre Developer Mode sur la télé et connecte-toi avec le compte créé à l''étape 1.',
        '4.  Active « Dev Mode Status ». La télé redémarre.',
        '5.  Rouvre Developer Mode et active « Key Server ».',
        '6.  Laisse cet écran affiché : il montre l''adresse IP de la télé et une Passphrase, demandées juste après.')
    PrepNote      = 'La télé et ce PC doivent être connectés au même réseau (la même box).'
    PrepLink      = 'Ouvrir le site LG Developer'
    Reuse         = 'Ma télé est déjà prête : {0}'
    ChooseTitle   = 'Choisir ta télé'
    ChooseIntro   = 'Voici les télés LG trouvées sur ton réseau. Clique sur la tienne.'
    ColName       = 'Nom'
    ColIp         = 'Adresse IP'
    ColDev        = 'Mode développeur'
    DevYes        = 'Prêt'
    DevNo         = 'Pas activé'
    UnnamedTv     = 'Télé en mode développeur'
    Searching     = 'Recherche des télés sur le réseau…'
    Found         = '{0} télé(s) trouvée(s).'
    NoneFound     = 'Aucune télé trouvée. Vérifie qu''elle est allumée et sur le même réseau, ou tape son adresse IP ci-dessous.'
    Search        = 'Rechercher à nouveau'
    ManualIp      = 'Ou tape l''adresse IP affichée en haut de l''app Developer Mode :'
    BadIp         = 'Choisis une télé dans la liste ou tape une adresse IP valide (par exemple 192.168.1.42).'
    NoDevMode     = 'La télé {0} ne répond pas en mode développeur. Vérifie que « Dev Mode Status » est activé dans l''app Developer Mode (la télé doit avoir redémarré).'
    PassTitle     = 'Connexion à la télé'
    PassIntro     = 'Sur la télé, dans Developer Mode, vérifie que « Key Server » est activé, puis recopie ici la Passphrase affichée (6 caractères, par exemple A1B2C3).'
    PassLabel     = 'Passphrase'
    Connecting    = 'Connexion à la télé…'
    NoKeyServer   = 'La télé ne donne pas sa clé. Active « Key Server » dans Developer Mode, puis réessaie.'
    BadPass       = 'Passphrase incorrecte. Recopie-la exactement comme elle s''affiche sur la télé.'
    SshFail       = 'La télé refuse la connexion : {0}'
    NoSsh         = 'Le client OpenSSH de Windows est absent. Ajoute-le dans Paramètres > Applications > Fonctionnalités facultatives > « Client OpenSSH », puis relance l''installateur.'
    Connected     = 'Connecté à la télé.'
    InstallTitle  = 'Installer Onyx'
    InstallIntro  = 'Tout est prêt. Clique sur « Installer Onyx » : ça prend moins d''une minute. La télé doit rester allumée.'
    ServerLabel   = 'Adresse du serveur Onyx (facultatif : sinon, la télé la demandera au premier lancement)'
    PkgLocal      = 'Paquet : {0} (dans le dossier de l''installateur)'
    PkgRemote     = 'Paquet : dernière version d''Onyx, téléchargée depuis GitHub'
    InstallBtn    = 'Installer Onyx'
    Downloading   = 'Téléchargement de la dernière version d''Onyx…'
    Downloaded    = 'Paquet prêt : {0}'
    Sending       = 'Envoi du paquet à la télé…'
    Installing    = 'Installation sur la télé…'
    Installed     = 'Onyx est installé.'
    Launching     = 'Ouverture d''Onyx sur la télé…'
    DlFail        = 'Téléchargement impossible : {0}'
    InstallFail   = 'L''installation a échoué : {0}'
    Timeout       = 'la télé n''a pas répondu à temps'
    BadServer     = 'L''adresse du serveur ne doit contenir que des lettres, chiffres et « . : / - _ ».'
    DoneTitle     = 'Onyx est sur ta télé'
    DoneText      = @(
        'Onyx est maintenant dans la liste des apps de la télé, comme les autres.',
        '',
        'Au premier lancement, tape l''adresse du serveur Onyx si elle est demandée, puis connecte-toi : scanne le QR code avec un téléphone déjà connecté à Onyx, ou utilise ton identifiant et ton mot de passe.',
        '',
        'Important : en mode développeur, LG supprime les apps installées si la session n''est pas prolongée pendant 50 heures. Clique sur « Prolonger la session » de temps en temps, ou ouvre Developer Mode sur la télé et appuie sur « Extend Session Time ». Si Onyx a disparu, relance simplement cet installateur.')
    LaunchBtn     = 'Ouvrir Onyx sur la télé'
    ExtendBtn     = 'Prolonger la session (50 h)'
    Extending     = 'Prolongation de la session de développeur…'
    Extended      = 'Session prolongée : 50 heures de plus.'
    ExtendFail    = 'Impossible de prolonger la session : {0}. Ouvre Developer Mode sur la télé et appuie sur « Extend Session Time ».'
    Launched      = 'Onyx s''ouvre sur la télé.'
    LaunchFail    = 'Impossible d''ouvrir Onyx : {0}'
    ErrorTitle    = 'Onyx – erreur'
    Unexpected    = 'Erreur inattendue : {0}'
} } else { @{
    Title         = 'Install Onyx on an LG TV'
    Steps         = @('Prepare the TV', 'Choose the TV', 'Connect', 'Install', 'Done')
    Back          = 'Back'
    Next          = 'Next'
    Close         = 'Close'
    PrepTitle     = 'Put the TV in developer mode'
    PrepIntro     = 'Until Onyx is on the LG Content Store, it installs in developer mode. You only do this once:'
    PrepSteps     = @(
        '1.  On this PC, create a free account on the LG Developer site (button below, then "Sign In" > "Create Account").',
        '2.  On the TV, open the LG Content Store, search for "Developer Mode" and install that app.',
        '3.  Open Developer Mode on the TV and sign in with the account from step 1.',
        '4.  Turn on "Dev Mode Status". The TV restarts.',
        '5.  Open Developer Mode again and turn on "Key Server".',
        '6.  Leave that screen up: it shows the TV''s IP address and a Passphrase, asked for next.')
    PrepNote      = 'The TV and this PC must be on the same network (the same router).'
    PrepLink      = 'Open the LG Developer site'
    Reuse         = 'My TV is already set up: {0}'
    ChooseTitle   = 'Choose your TV'
    ChooseIntro   = 'These are the LG TVs found on your network. Click yours.'
    ColName       = 'Name'
    ColIp         = 'IP address'
    ColDev        = 'Developer mode'
    DevYes        = 'Ready'
    DevNo         = 'Off'
    UnnamedTv     = 'TV in developer mode'
    Searching     = 'Looking for TVs on the network…'
    Found         = '{0} TV(s) found.'
    NoneFound     = 'No TV found. Check that it is on and on the same network, or type its IP address below.'
    Search        = 'Search again'
    ManualIp      = 'Or type the IP address shown at the top of the Developer Mode app:'
    BadIp         = 'Pick a TV in the list or type a valid IP address (for example 192.168.1.42).'
    NoDevMode     = 'The TV at {0} does not answer in developer mode. Check that "Dev Mode Status" is on in the Developer Mode app (the TV must have restarted).'
    PassTitle     = 'Connect to the TV'
    PassIntro     = 'On the TV, in Developer Mode, check that "Key Server" is on, then copy the Passphrase it shows here (6 characters, for example A1B2C3).'
    PassLabel     = 'Passphrase'
    Connecting    = 'Connecting to the TV…'
    NoKeyServer   = 'The TV does not hand out its key. Turn on "Key Server" in Developer Mode, then try again.'
    BadPass       = 'Wrong passphrase. Copy it exactly as the TV shows it.'
    SshFail       = 'The TV refuses the connection: {0}'
    NoSsh         = 'The Windows OpenSSH client is missing. Add it in Settings > Apps > Optional features > "OpenSSH Client", then run the installer again.'
    Connected     = 'Connected to the TV.'
    InstallTitle  = 'Install Onyx'
    InstallIntro  = 'All set. Click "Install Onyx": it takes less than a minute. Keep the TV on.'
    ServerLabel   = 'Onyx server address (optional: otherwise the TV asks for it on first launch)'
    PkgLocal      = 'Package: {0} (in the installer folder)'
    PkgRemote     = 'Package: latest Onyx version, downloaded from GitHub'
    InstallBtn    = 'Install Onyx'
    Downloading   = 'Downloading the latest Onyx version…'
    Downloaded    = 'Package ready: {0}'
    Sending       = 'Sending the package to the TV…'
    Installing    = 'Installing on the TV…'
    Installed     = 'Onyx is installed.'
    Launching     = 'Opening Onyx on the TV…'
    DlFail        = 'Download failed: {0}'
    InstallFail   = 'Installation failed: {0}'
    Timeout       = 'the TV did not answer in time'
    BadServer     = 'The server address may only contain letters, digits and ". : / - _".'
    DoneTitle     = 'Onyx is on your TV'
    DoneText      = @(
        'Onyx is now in the TV''s app list, like any other app.',
        '',
        'On first launch, type the Onyx server address if asked, then sign in: scan the QR code with a phone already signed in to Onyx, or use your username and password.',
        '',
        'Important: in developer mode, LG removes installed apps if the session is not extended within 50 hours. Click "Extend session" now and then, or open Developer Mode on the TV and press "Extend Session Time". If Onyx is gone, just run this installer again.')
    LaunchBtn     = 'Open Onyx on the TV'
    ExtendBtn     = 'Extend session (50 h)'
    Extending     = 'Extending the developer session…'
    Extended      = 'Session extended: 50 more hours.'
    ExtendFail    = 'Could not extend the session: {0}. Open Developer Mode on the TV and press "Extend Session Time".'
    Launched      = 'Onyx is opening on the TV.'
    LaunchFail    = 'Could not open Onyx: {0}'
    ErrorTitle    = 'Onyx – error'
    Unexpected    = 'Unexpected error: {0}'
} }

# ---------------------------------------------------------------------------
# Outils
# ---------------------------------------------------------------------------

function Write-Log([string]$Line) {
    try { Add-Content -Path $LogPath -Value ('{0:u}  {1}' -f (Get-Date), $Line) -Encoding UTF8 } catch { }
}

# Laisse la fenêtre se redessiner pendant une attente.
function Wait-Ui([int]$Ms = 30) {
    [System.Windows.Forms.Application]::DoEvents()
    Start-Sleep -Milliseconds $Ms
}

# ssh.exe / ssh-keygen.exe de Windows (Sysnative : PowerShell 32 bits).
function Get-SshTool([string]$Name) {
    foreach ($dir in @("$env:WINDIR\System32\OpenSSH", "$env:WINDIR\Sysnative\OpenSSH")) {
        $path = Join-Path $dir "$Name.exe"
        if (Test-Path $path) { return $path }
    }
    $cmd = Get-Command "$Name.exe" -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    return $null
}

function ConvertTo-Arg([string]$Value) { '"' + ($Value -replace '"', '\"') + '"' }

# Lance un programme sans bloquer la fenêtre. Les arguments sont une chaîne
# brute : PowerShell 5.1 perdrait les arguments vides (ssh-keygen -N "").
# OnLine reçoit chaque ligne de la sortie ; s'il rend $true, on arrête.
function Invoke-Native {
    param([string]$File, [string]$Arguments, [string]$InputFile,
        [int]$TimeoutSec = 30, [scriptblock]$OnLine)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $File
    $psi.Arguments = $Arguments
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = [bool]$InputFile
    $psi.StandardOutputEncoding = [Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [Text.Encoding]::UTF8
    # L'entrée redirigée s'ouvre avec l'encodage de la console : en UTF-8,
    # .NET y écrit d'abord un BOM, qui corromprait le paquet envoyé.
    $savedInput = $null
    if ($InputFile) {
        try {
            $savedInput = [Console]::InputEncoding
            [Console]::InputEncoding = New-Object Text.UTF8Encoding $false
        } catch { $savedInput = $null }
    }
    try { $proc = [System.Diagnostics.Process]::Start($psi) }
    finally { if ($savedInput) { try { [Console]::InputEncoding = $savedInput } catch { } } }
    $errTask = $proc.StandardError.ReadToEndAsync()
    $copy = $null; $source = $null
    if ($InputFile) {
        $source = [IO.File]::OpenRead($InputFile)
        $copy = $source.CopyToAsync($proc.StandardInput.BaseStream)
    }
    $out = New-Object Text.StringBuilder
    $lineTask = $proc.StandardOutput.ReadLineAsync()
    $deadline = (Get-Date).AddSeconds($TimeoutSec)
    $timedOut = $false; $stopped = $false
    while ($true) {
        if ($copy -and $copy.IsCompleted) {
            $source.Dispose(); $proc.StandardInput.Close(); $copy = $null
        }
        if ($lineTask.IsCompleted) {
            $line = $lineTask.Result
            if ($null -eq $line) { break }
            [void]$out.AppendLine($line)
            if ($OnLine -and (& $OnLine $line)) { $stopped = $true; break }
            $lineTask = $proc.StandardOutput.ReadLineAsync()
            continue
        }
        if ((Get-Date) -gt $deadline) { $timedOut = $true; break }
        Wait-Ui
    }
    if ($source) { $source.Dispose() }
    if (-not $proc.HasExited) {
        try { $proc.Kill() } catch { }
    }
    while (-not $proc.WaitForExit(50)) { Wait-Ui }
    $err = if ($errTask.Wait(2000)) { $errTask.Result } else { '' }
    [pscustomobject]@{
        ExitCode = $proc.ExitCode
        Out      = $out.ToString()
        Err      = $err.Trim()
        TimedOut = $timedOut
        Stopped  = $stopped
    }
}

# Une commande sur la télé, par SSH (port 9922, clé du Key Server). webOS
# n'accepte que des signatures ssh-rsa, que les OpenSSH récents désactivent.
function Invoke-Tv {
    param([string]$Command, [string]$InputFile, [int]$TimeoutSec = 30, [scriptblock]$OnLine)
    $sshArgs = @('-T')
    if (-not $InputFile) { $sshArgs += '-n' }
    $sshArgs += @(
        '-p', $TvSshPort, '-i', (ConvertTo-Arg $KeyPath),
        '-o', 'BatchMode=yes',
        '-o', 'StrictHostKeyChecking=no',
        '-o', ('UserKnownHostsFile=' + (ConvertTo-Arg $KnownHosts)),
        '-o', 'ConnectTimeout=8',
        '-o', 'ServerAliveInterval=10',
        '-o', 'HostKeyAlgorithms=+ssh-rsa',
        '-o', 'PubkeyAcceptedKeyTypes=+ssh-rsa',
        '-o', 'LogLevel=ERROR',
        "$TvUser@$($script:TvIp)",
        (ConvertTo-Arg $Command))
    Write-Log "tv> $Command"
    $r = Invoke-Native -File $script:Ssh -Arguments ($sshArgs -join ' ') -InputFile $InputFile `
        -TimeoutSec $TimeoutSec -OnLine $OnLine
    Write-Log ("tv< exit={0} timeout={1} out={2} err={3}" -f $r.ExitCode, $r.TimedOut, $r.Out.Trim(), $r.Err)
    $r
}

function Test-TcpPort([string]$Ip, [int]$Port, [int]$TimeoutMs = 1500) {
    $client = New-Object Net.Sockets.TcpClient
    try {
        $task = $client.ConnectAsync($Ip, $Port)
        $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
        while (-not $task.IsCompleted -and (Get-Date) -lt $deadline) { Wait-Ui 20 }
        return $task.IsCompleted -and -not $task.IsFaulted -and $client.Connected
    } catch { return $false } finally { $client.Close() }
}

function Test-IpAddress([string]$Value) {
    $ip = $null
    $Value -match '^\d{1,3}(\.\d{1,3}){3}$' -and [Net.IPAddress]::TryParse($Value, [ref]$ip)
}

# ---------------------------------------------------------------------------
# Recherche des télés
# ---------------------------------------------------------------------------

# Les adresses IPv4 de ce PC sur un réseau local avec passerelle (la box) :
# pas les cartes virtuelles (WSL, Hyper-V) ni les VPN.
function Get-LocalIPv4 {
    foreach ($nic in [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces()) {
        if ($nic.OperationalStatus -ne 'Up') { continue }
        if ($nic.NetworkInterfaceType -in @('Loopback', 'Tunnel')) { continue }
        $props = $nic.GetIPProperties()
        if ($props.GatewayAddresses.Count -eq 0) { continue }
        foreach ($u in $props.UnicastAddresses) {
            $a = $u.Address
            if ($a.AddressFamily -ne 'InterNetwork') { continue }
            $text = $a.ToString()
            if ($text -match '^(10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)') { $a }
        }
    }
}

# Les télés LG répondent en SSDP (le service « second screen » de webOS).
function Find-SsdpTvs([double]$Seconds = 2.5) {
    $tvs = @{}
    $clients = @()
    $target = New-Object Net.IPEndPoint ([Net.IPAddress]::Parse('239.255.255.250')), 1900
    foreach ($addr in Get-LocalIPv4) {
        try {
            $c = New-Object Net.Sockets.UdpClient (New-Object Net.IPEndPoint $addr, 0)
            foreach ($st in @('urn:lge-com:service:webos-second-screen:1', 'urn:dial-multiscreen-org:service:dial:1')) {
                $msg = "M-SEARCH * HTTP/1.1`r`nHOST: 239.255.255.250:1900`r`nMAN: `"ssdp:discover`"`r`nMX: 2`r`nST: $st`r`n`r`n"
                $bytes = [Text.Encoding]::ASCII.GetBytes($msg)
                [void]$c.Send($bytes, $bytes.Length, $target)
            }
            $clients += $c
        } catch { Write-Log "ssdp $addr : $($_.Exception.Message)" }
    }
    $deadline = (Get-Date).AddSeconds($Seconds)
    while ((Get-Date) -lt $deadline) {
        foreach ($c in $clients) {
            while ($c.Available -gt 0) {
                $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any), 0
                $text = [Text.Encoding]::UTF8.GetString($c.Receive([ref]$from))
                if ($text -notmatch '(?i)webos|lge-com|lge\.com') { continue }
                $ip = $from.Address.ToString()
                if (-not $tvs.ContainsKey($ip)) { $tvs[$ip] = @{ Ip = $ip; Name = $null; Location = $null } }
                if ($text -match '(?im)^LOCATION:\s*(\S+)') { $tvs[$ip].Location = $Matches[1] }
                if ($text -match '(?im)^DLNADeviceName\.lge\.com:\s*(.+?)\s*$') {
                    $tvs[$ip].Name = [Uri]::UnescapeDataString($Matches[1])
                }
            }
        }
        Wait-Ui 50
    }
    $clients | ForEach-Object { $_.Close() }
    # Le nom donné à la télé, dans sa description UPnP.
    foreach ($tv in $tvs.Values) {
        if ($tv.Name -or -not $tv.Location) { continue }
        try {
            $req = [Net.WebRequest]::Create($tv.Location)
            $req.Timeout = 1500
            $resp = $req.GetResponse()
            $xml = (New-Object IO.StreamReader $resp.GetResponseStream()).ReadToEnd()
            $resp.Close()
            if ($xml -match '<friendlyName>([^<]+)</friendlyName>') {
                $tv.Name = [Net.WebUtility]::HtmlDecode($Matches[1])
            }
        } catch { }
        Wait-Ui 0
    }
    $tvs.Values
}

# Les appareils du réseau (/24 autour de ce PC) qui ont le port SSH du mode
# développeur ouvert : trouve une télé même si elle ne répond pas en SSDP.
function Find-DevModeHosts([int]$TimeoutMs = 1500) {
    $probes = @()
    foreach ($addr in Get-LocalIPv4) {
        $parts = $addr.ToString().Split('.')
        $prefix = $parts[0..2] -join '.'
        foreach ($i in 1..254) {
            if ($i -eq [int]$parts[3]) { continue }
            $client = New-Object Net.Sockets.TcpClient
            $probes += [pscustomobject]@{ Ip = "$prefix.$i"; Client = $client; Task = $client.ConnectAsync("$prefix.$i", $TvSshPort) }
        }
    }
    $deadline = (Get-Date).AddMilliseconds($TimeoutMs)
    while ((Get-Date) -lt $deadline -and ($probes | Where-Object { -not $_.Task.IsCompleted })) { Wait-Ui 50 }
    $open = $probes | Where-Object { $_.Task.IsCompleted -and -not $_.Task.IsFaulted -and $_.Client.Connected } |
        ForEach-Object { $_.Ip }
    $probes | ForEach-Object { try { $_.Client.Close() } catch { } }
    $open
}

function Find-Tvs {
    $byIp = @{}
    foreach ($tv in Find-SsdpTvs) {
        $byIp[$tv.Ip] = [pscustomobject]@{ Ip = $tv.Ip; Name = $tv.Name; DevMode = $false }
    }
    $dev = @(Find-DevModeHosts)
    foreach ($ip in $dev) {
        if ($byIp.ContainsKey($ip)) { $byIp[$ip].DevMode = $true }
        else { $byIp[$ip] = [pscustomobject]@{ Ip = $ip; Name = $null; DevMode = $true } }
    }
    foreach ($tv in $byIp.Values) {
        if (-not $tv.Name) { $tv.Name = if ($tv.DevMode) { $S.UnnamedTv } else { 'LG TV' } }
    }
    $byIp.Values | Sort-Object @{ Expression = 'DevMode'; Descending = $true }, Name
}

# ---------------------------------------------------------------------------
# Clé, installation, lancement
# ---------------------------------------------------------------------------

function Save-TvConfig {
    @{ ip = $script:TvIp; name = $script:TvName } | ConvertTo-Json | Set-Content -Path $ConfigPath -Encoding UTF8
}

function Read-TvConfig {
    if (-not (Test-Path $ConfigPath) -or -not (Test-Path $KeyPath)) { return $null }
    try { Get-Content $ConfigPath -Raw | ConvertFrom-Json } catch { $null }
}

# OpenSSH pour Windows refuse une clé privée lisible par d'autres comptes.
function Protect-KeyFile([string]$Path) {
    $sid = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
    $icacls = Join-Path $env:WINDIR 'System32\icacls.exe'
    $r = Invoke-Native -File $icacls -Arguments ((ConvertTo-Arg $Path) + " /inheritance:r /grant:r *${sid}:F")
    if ($r.ExitCode -ne 0) { Write-Log "icacls: $($r.Out) $($r.Err)" }
}

# La clé du Key Server, chiffrée par la passphrase, enregistrée déchiffrée
# (ssh n'aurait sinon aucun moyen de recevoir la passphrase sans la demander).
function Connect-Tv([string]$Passphrase) {
    $pem = $null
    try {
        $req = [Net.WebRequest]::Create("http://$($script:TvIp):$TvKeyPort/webos_rsa")
        $req.Timeout = 6000
        $resp = $req.GetResponse()
        $pem = (New-Object IO.StreamReader $resp.GetResponseStream()).ReadToEnd()
        $resp.Close()
    } catch { Write-Log "key server: $($_.Exception.Message)" }
    if ($pem -notmatch 'PRIVATE KEY') { throw $S.NoKeyServer }

    $keygen = Get-SshTool 'ssh-keygen'
    $unlocked = $false
    foreach ($candidate in @($Passphrase, $Passphrase.ToUpperInvariant()) | Select-Object -Unique) {
        Remove-Item $KeyPath -Force -ErrorAction SilentlyContinue
        [IO.File]::WriteAllText($KeyPath, ($pem -replace "`r`n", "`n"), (New-Object Text.UTF8Encoding $false))
        Protect-KeyFile $KeyPath
        $r = Invoke-Native -File $keygen -Arguments ('-p -P ' + (ConvertTo-Arg $candidate) + ' -N "" -f ' + (ConvertTo-Arg $KeyPath))
        Write-Log "ssh-keygen exit=$($r.ExitCode) $($r.Err)"
        if ($r.ExitCode -eq 0) { $unlocked = $true; break }
    }
    if (-not $unlocked) {
        Remove-Item $KeyPath -Force -ErrorAction SilentlyContinue
        throw $S.BadPass
    }
    Test-TvConnection
    Save-TvConfig
}

function Test-TvConnection {
    $r = Invoke-Tv 'echo onyx-ok' -TimeoutSec 20
    if ($r.Out -notmatch 'onyx-ok') {
        $why = if ($r.TimedOut) { $S.Timeout } elseif ($r.Err) { $r.Err } else { "exit $($r.ExitCode)" }
        throw ($S.SshFail -f $why)
    }
}

function Get-LocalPackage {
    if (-not $Here) { return $null }
    Get-ChildItem -Path $Here -Filter '*.ipk' -File -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
}

function Get-OnyxPackage([scriptblock]$Log) {
    $local = Get-LocalPackage
    if ($local) { return $local.FullName }
    $null = & $Log $S.Downloading
    try {
        $release = Invoke-RestMethod -Uri "https://api.github.com/repos/$Repo/releases/latest" -TimeoutSec 30 `
            -Headers @{ 'User-Agent' = 'Onyx-TV-Installer'; 'Accept' = 'application/vnd.github+json' }
        $asset = $release.assets | Where-Object { $_.name -like '*-webos.ipk' } | Select-Object -First 1
        if (-not $asset) { throw "no webOS package in $($release.tag_name)" }
        $dest = Join-Path $DataDir $asset.name
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $dest -UseBasicParsing -TimeoutSec 120
    } catch {
        throw ($S.DlFail -f $_.Exception.Message)
    }
    $null = & $Log ($S.Downloaded -f $asset.name)
    $dest
}

function Install-Onyx([string]$Ipk, [scriptblock]$Log) {
    $remote = "$RemoteTemp/onyx.ipk"
    $null = & $Log $S.Sending
    $r = Invoke-Tv "mkdir -p $RemoteTemp"
    if ($r.ExitCode -ne 0) { throw ($S.InstallFail -f $r.Err) }
    $r = Invoke-Tv "cat > $remote" -InputFile $Ipk -TimeoutSec 120
    if ($r.ExitCode -ne 0 -or $r.TimedOut) { throw ($S.InstallFail -f $(if ($r.TimedOut) { $S.Timeout } else { $r.Err })) }
    $size = (Get-Item $Ipk).Length
    $r = Invoke-Tv "wc -c < $remote"
    if ($r.Out -match '(\d+)' -and [int64]$Matches[1] -ne $size) {
        throw ($S.InstallFail -f "$($Matches[1]) / $size bytes")
    }

    # L'installeur de webOS répond par une suite de messages JSON, un par
    # ligne, jusqu'à « installed » ou une erreur (comme ares-install).
    $null = & $Log $S.Installing
    $state = @{ Ok = $false; Error = $null }
    $onLine = {
        param($line)
        if ($line -match '"state"\s*:\s*"installed"' -or $line -match '"statusValue"\s*:\s*30\b') {
            $state.Ok = $true; return $true
        }
        if ($line -match '"returnValue"\s*:\s*false' -or $line -match '"state"\s*:\s*"[^"]*fail' -or
            $line -match '"errorCode"\s*:\s*"?-?[1-9]') {
            $state.Error = $line; return $true
        }
        return $false
    }.GetNewClosure()
    $payload = '{"id":"com.ares.defaultName","ipkUrl":"' + $remote + '","subscribe":true}'
    $r = Invoke-Tv "/usr/bin/luna-send-pub -i luna://com.webos.appInstallService/dev/install '$payload'" `
        -TimeoutSec 180 -OnLine $onLine
    [void](Invoke-Tv "rm -f $remote")
    if (-not $state.Ok) {
        $why = if ($state.Error) { $state.Error } elseif ($r.TimedOut) { $S.Timeout } elseif ($r.Err) { $r.Err } else { $r.Out.Trim() }
        throw ($S.InstallFail -f $why)
    }
    $null = & $Log $S.Installed
}

# Ouvre Onyx ; l'adresse du serveur passe en paramètre de lancement, que le
# lanceur enregistre (app/webos/index.html).
function Start-Onyx([string]$Server) {
    $payload = '{"id":"' + $AppId + '"'
    if ($Server) { $payload += ',"params":{"server":"' + $Server + '"}' }
    $payload += '}'
    $r = Invoke-Tv "/usr/bin/luna-send-pub -n 1 luna://com.webos.applicationManager/launch '$payload'"
    if ($r.Out -notmatch '"returnValue"\s*:\s*true') {
        throw ($S.LaunchFail -f $(if ($r.Out.Trim()) { $r.Out.Trim() } else { $r.Err }))
    }
}

# Repousse de 50 heures la fin de la session de développeur, comme le bouton
# « Extend Session Time » de l'app Developer Mode : le jeton de session est
# sur la télé, le compteur chez LG.
function Reset-DevSession {
    $r = Invoke-Tv 'cat /var/luna/preferences/devmode_enabled'
    $token = $r.Out.Trim()
    if (-not $token -or $token -match '\s') { throw ($S.ExtendFail -f 'token') }
    try {
        $resp = Invoke-WebRequest -UseBasicParsing -TimeoutSec 30 `
            -Uri ('https://developer.lge.com/secure/ResetDevModeSession.dev?sessionToken=' + [Uri]::EscapeDataString($token))
    } catch { throw ($S.ExtendFail -f $_.Exception.Message) }
    Write-Log "extend: $($resp.Content)"
    if ($resp.Content -notmatch '(?i)success') { throw ($S.ExtendFail -f $resp.Content) }
}

function Get-DefaultServer {
    $file = Join-Path $Here 'serveur.txt'
    if (-not (Test-Path $file)) { return '' }
    $line = Get-Content $file -Encoding UTF8 | ForEach-Object { $_.Trim() } |
        Where-Object { $_ -and -not $_.StartsWith('#') } | Select-Object -First 1
    if ($line) { $line } else { '' }
}

# ---------------------------------------------------------------------------
# Interface
# ---------------------------------------------------------------------------

$Bg = [Drawing.ColorTranslator]::FromHtml('#121414')
$Surface = [Drawing.ColorTranslator]::FromHtml('#1c1f1f')
$Surface2 = [Drawing.ColorTranslator]::FromHtml('#262a2a')
$Ink = [Drawing.ColorTranslator]::FromHtml('#e8e6e4')
$Muted = [Drawing.ColorTranslator]::FromHtml('#9a9894')
$ErrorColor = [Drawing.ColorTranslator]::FromHtml('#ff8a80')
$OkColor = [Drawing.ColorTranslator]::FromHtml('#8fd19e')
$FontBody = New-Object Drawing.Font 'Segoe UI', 10.5
$FontSmall = New-Object Drawing.Font 'Segoe UI', 9.5
$FontTitle = New-Object Drawing.Font 'Segoe UI Semibold', 17
$FontBrand = New-Object Drawing.Font 'Segoe UI Semibold', 22
$FontStep = New-Object Drawing.Font 'Segoe UI', 10.5
$FontStepOn = New-Object Drawing.Font 'Segoe UI Semibold', 10.5

function New-Text([string]$Text, $Font = $FontBody, $Color = $Ink) {
    $l = New-Object Windows.Forms.Label
    $l.Text = $Text
    $l.Font = $Font
    $l.ForeColor = $Color
    $l.AutoSize = $true
    # Dock Fill dans une TableLayoutPanel : le texte revient à la ligne.
    $l.Dock = 'Fill'
    $l.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 12
    $l
}

function New-Button([string]$Text, [bool]$Primary = $false) {
    $b = New-Object Windows.Forms.Button
    $b.Text = $Text
    $b.Font = $FontBody
    $b.FlatStyle = 'Flat'
    $b.AutoSize = $true
    $b.Padding = New-Object Windows.Forms.Padding 14, 4, 14, 4
    $b.Cursor = [Windows.Forms.Cursors]::Hand
    if ($Primary) {
        $b.BackColor = $Ink; $b.ForeColor = $Bg; $b.FlatAppearance.BorderColor = $Ink
    } else {
        $b.BackColor = $Surface2; $b.ForeColor = $Ink; $b.FlatAppearance.BorderColor = $Surface2
    }
    $b
}

function New-TextBox {
    $t = New-Object Windows.Forms.TextBox
    $t.Font = $FontBody
    $t.BackColor = $Surface
    $t.ForeColor = $Ink
    $t.BorderStyle = 'FixedSingle'
    $t.Dock = 'Fill'
    $t.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 12
    $t
}

# Une page : une colonne de lignes à hauteur de leur contenu.
function New-Page {
    $p = New-Object Windows.Forms.TableLayoutPanel
    $p.Dock = 'Fill'
    $p.ColumnCount = 1
    [void]$p.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle 'Percent', 100))
    $p.Visible = $false
    $p
}

function Add-Row($Page, $Control, [string]$Size = 'AutoSize', [float]$Height = 0) {
    $style = if ($Size -eq 'AutoSize') { New-Object Windows.Forms.RowStyle 'AutoSize' } else { New-Object Windows.Forms.RowStyle $Size, $Height }
    [void]$Page.RowStyles.Add($style)
    $Page.RowCount = $Page.RowStyles.Count
    $Page.Controls.Add($Control, 0, $Page.RowCount - 1)
    $Control
}

$script:TvIp = $null
$script:TvName = $null
$script:Ssh = Get-SshTool 'ssh'
$script:Busy = $false
$script:Current = 0
$script:SearchedOnce = $false

$form = New-Object Windows.Forms.Form
$form.SuspendLayout()
$form.Text = $S.Title
$form.ClientSize = New-Object Drawing.Size 900, 600
$form.MinimumSize = New-Object Drawing.Size 820, 560
$form.StartPosition = 'CenterScreen'
$form.BackColor = $Bg
$form.ForeColor = $Ink
$form.Font = $FontBody
$iconFile = Join-Path $Here 'icon.png'
if (Test-Path $iconFile) {
    try { $form.Icon = [Drawing.Icon]::FromHandle((New-Object Drawing.Bitmap $iconFile).GetHicon()) } catch { }
}

# Colonne de gauche : les étapes.
$side = New-Object Windows.Forms.Panel
$side.Dock = 'Left'
$side.Width = 230
$side.BackColor = $Surface
$side.Padding = New-Object Windows.Forms.Padding 24, 28, 16, 16
$sideList = New-Object Windows.Forms.FlowLayoutPanel
$sideList.Dock = 'Fill'
$sideList.FlowDirection = 'TopDown'
$sideList.WrapContents = $false
$side.Controls.Add($sideList)
$brand = New-Object Windows.Forms.Label
$brand.Text = 'Onyx'
$brand.Font = $FontBrand
$brand.ForeColor = $Ink
$brand.AutoSize = $true
$brand.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 2
$sideList.Controls.Add($brand)
$sub = New-Object Windows.Forms.Label
$sub.Text = 'LG webOS'
$sub.Font = $FontSmall
$sub.ForeColor = $Muted
$sub.AutoSize = $true
$sub.Margin = New-Object Windows.Forms.Padding 2, 0, 0, 28
$sideList.Controls.Add($sub)
$stepLabels = @()
for ($i = 0; $i -lt $S.Steps.Count; $i++) {
    $l = New-Object Windows.Forms.Label
    $l.Text = '{0}   {1}' -f ($i + 1), $S.Steps[$i]
    $l.AutoSize = $true
    $l.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 16
    $sideList.Controls.Add($l)
    $stepLabels += $l
}

# Barre du bas : Retour / Suivant.
$bottom = New-Object Windows.Forms.FlowLayoutPanel
$bottom.Dock = 'Bottom'
$bottom.Height = 64
$bottom.FlowDirection = 'RightToLeft'
$bottom.Padding = New-Object Windows.Forms.Padding 0, 12, 24, 12
$nextButton = New-Button $S.Next $true
$backButton = New-Button $S.Back
$bottom.Controls.Add($nextButton)
$bottom.Controls.Add($backButton)

$content = New-Object Windows.Forms.Panel
$content.Dock = 'Fill'
$content.Padding = New-Object Windows.Forms.Padding 32, 28, 32, 0

# --- Page 1 : préparer la télé ---
$pagePrep = New-Page
[void](Add-Row $pagePrep (New-Text $S.PrepTitle $FontTitle))
[void](Add-Row $pagePrep (New-Text $S.PrepIntro $FontBody $Muted))
foreach ($step in $S.PrepSteps) {
    $t = New-Text $step
    $t.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 8
    [void](Add-Row $pagePrep $t)
}
$prepNote = Add-Row $pagePrep (New-Text $S.PrepNote $FontBody $Muted)
$prepNote.Margin = New-Object Windows.Forms.Padding 0, 8, 0, 16
$prepButtons = New-Object Windows.Forms.FlowLayoutPanel
$prepButtons.AutoSize = $true
$prepButtons.Dock = 'Fill'
$linkButton = New-Button $S.PrepLink
$linkButton.add_Click({ Start-Process 'https://webostv.developer.lge.com/' })
$prepButtons.Controls.Add($linkButton)
$reuseButton = New-Button ''
$reuseButton.Visible = $false
$prepButtons.Controls.Add($reuseButton)
[void](Add-Row $pagePrep $prepButtons)

# --- Page 2 : choisir la télé ---
$pageChoose = New-Page
[void](Add-Row $pageChoose (New-Text $S.ChooseTitle $FontTitle))
[void](Add-Row $pageChoose (New-Text $S.ChooseIntro $FontBody $Muted))
$list = New-Object Windows.Forms.ListView
$list.View = 'Details'
$list.FullRowSelect = $true
$list.MultiSelect = $false
$list.HideSelection = $false
$list.HeaderStyle = 'Nonclickable'
$list.BackColor = $Surface
$list.ForeColor = $Ink
$list.BorderStyle = 'None'
$list.Dock = 'Fill'
$list.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 8
[void]$list.Columns.Add($S.ColName, 260)
[void]$list.Columns.Add($S.ColIp, 150)
[void]$list.Columns.Add($S.ColDev, 150)
# En-têtes sombres : Windows les dessine en clair sinon.
$list.OwnerDraw = $true
$list.add_DrawColumnHeader({
        param($sender, $e)
        $brush = New-Object Drawing.SolidBrush $Surface2
        $e.Graphics.FillRectangle($brush, $e.Bounds)
        $brush.Dispose()
        $r = $e.Bounds; $r.X += 6
        [Windows.Forms.TextRenderer]::DrawText($e.Graphics, $e.Header.Text, $FontSmall, $r, $Muted,
            [Windows.Forms.TextFormatFlags]'VerticalCenter, Left')
    })
$list.add_DrawItem({ param($sender, $e) $e.DrawDefault = $true })
$list.add_DrawSubItem({ param($sender, $e) $e.DrawDefault = $true })
# La dernière colonne prend la largeur restante : pas de bout d'en-tête blanc.
$list.add_Resize({
        $rest = $list.ClientSize.Width - $list.Columns[0].Width - $list.Columns[1].Width
        if ($rest -gt 60) { $list.Columns[2].Width = $rest }
    })
[void](Add-Row $pageChoose $list 'Absolute' 190)
$searchRow = New-Object Windows.Forms.FlowLayoutPanel
$searchRow.AutoSize = $true
$searchRow.Dock = 'Fill'
$searchRow.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 12
$searchButton = New-Button $S.Search
$searchStatus = New-Object Windows.Forms.Label
$searchStatus.AutoSize = $true
$searchStatus.ForeColor = $Muted
$searchStatus.Margin = New-Object Windows.Forms.Padding 12, 9, 0, 0
$searchRow.Controls.Add($searchButton)
$searchRow.Controls.Add($searchStatus)
[void](Add-Row $pageChoose $searchRow)
[void](Add-Row $pageChoose (New-Text $S.ManualIp $FontBody $Muted))
$ipBox = Add-Row $pageChoose (New-TextBox)
$ipBox.MaxLength = 15
$chooseError = Add-Row $pageChoose (New-Text '' $FontBody $ErrorColor)

# --- Page 3 : passphrase ---
$pagePass = New-Page
[void](Add-Row $pagePass (New-Text $S.PassTitle $FontTitle))
$passIntro = Add-Row $pagePass (New-Text $S.PassIntro $FontBody $Muted)
[void](Add-Row $pagePass (New-Text $S.PassLabel))
$passBox = Add-Row $pagePass (New-TextBox)
$passBox.CharacterCasing = 'Upper'
$passBox.MaxLength = 16
$passBox.Font = New-Object Drawing.Font 'Consolas', 16
$passStatus = Add-Row $pagePass (New-Text '' $FontBody $Muted)

# --- Page 4 : installation ---
$pageInstall = New-Page
[void](Add-Row $pageInstall (New-Text $S.InstallTitle $FontTitle))
$installIntro = Add-Row $pageInstall (New-Text $S.InstallIntro $FontBody $Muted)
[void](Add-Row $pageInstall (New-Text $S.ServerLabel))
$serverBox = Add-Row $pageInstall (New-TextBox)
$serverBox.Text = Get-DefaultServer
$pkgLabel = Add-Row $pageInstall (New-Text '' $FontSmall $Muted)
$installButtons = New-Object Windows.Forms.FlowLayoutPanel
$installButtons.AutoSize = $true
$installButtons.Dock = 'Fill'
$installButtons.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 14
$installButton = New-Button $S.InstallBtn $true
$installExtendButton = New-Button $S.ExtendBtn
$installButtons.Controls.Add($installButton)
$installButtons.Controls.Add($installExtendButton)
[void](Add-Row $pageInstall $installButtons)
$progress = Add-Row $pageInstall (New-Object Windows.Forms.ProgressBar)
$progress.Style = 'Marquee'
$progress.Dock = 'Fill'
$progress.Height = 6
$progress.Visible = $false
$progress.Margin = New-Object Windows.Forms.Padding 0, 0, 0, 10
$logBox = New-Object Windows.Forms.TextBox
$logBox.Multiline = $true
$logBox.ReadOnly = $true
$logBox.ScrollBars = 'Vertical'
$logBox.BackColor = $Surface
$logBox.ForeColor = $Ink
$logBox.BorderStyle = 'None'
$logBox.Font = $FontSmall
$logBox.Dock = 'Fill'
[void](Add-Row $pageInstall $logBox 'Percent' 100)

# --- Page 5 : terminé ---
$pageDone = New-Page
[void](Add-Row $pageDone (New-Text $S.DoneTitle $FontTitle))
[void](Add-Row $pageDone (New-Text ($S.DoneText -join "`r`n")))
$doneButtons = New-Object Windows.Forms.FlowLayoutPanel
$doneButtons.AutoSize = $true
$doneButtons.Dock = 'Fill'
$doneButtons.Margin = New-Object Windows.Forms.Padding 0, 8, 0, 12
$launchButton = New-Button $S.LaunchBtn $true
$extendButton = New-Button $S.ExtendBtn
$doneButtons.Controls.Add($launchButton)
$doneButtons.Controls.Add($extendButton)
[void](Add-Row $pageDone $doneButtons)
$doneStatus = Add-Row $pageDone (New-Text '' $FontBody $Muted)

$pages = @($pagePrep, $pageChoose, $pagePass, $pageInstall, $pageDone)
foreach ($p in $pages) { $content.Controls.Add($p) }

$form.Controls.Add($content)
$form.Controls.Add($bottom)
$form.Controls.Add($side)
$form.AutoScaleDimensions = New-Object Drawing.SizeF 96, 96
$form.AutoScaleMode = 'Dpi'
$form.ResumeLayout($false)

function Show-Page([int]$Index) {
    $script:Current = $Index
    for ($i = 0; $i -lt $pages.Count; $i++) { $pages[$i].Visible = ($i -eq $Index) }
    for ($i = 0; $i -lt $stepLabels.Count; $i++) {
        $stepLabels[$i].Font = if ($i -eq $Index) { $FontStepOn } else { $FontStep }
        $stepLabels[$i].ForeColor = if ($i -eq $Index) { $Ink } elseif ($i -lt $Index) { $OkColor } else { $Muted }
    }
    $backButton.Visible = $Index -gt 0 -and $Index -lt 4
    $nextButton.Visible = $Index -ne 3
    $nextButton.Text = if ($Index -eq 4) { $S.Close } else { $S.Next }
    switch ($Index) {
        1 { if (-not $script:SearchedOnce) { Search-Tvs } }
        2 { $passBox.Focus() | Out-Null }
        3 {
            $local = Get-LocalPackage
            $pkgLabel.Text = if ($local) { $S.PkgLocal -f $local.Name } else { $S.PkgRemote }
        }
    }
}

function Set-Busy([bool]$On) {
    $script:Busy = $On
    $form.UseWaitCursor = $On
    foreach ($b in @($nextButton, $backButton, $searchButton, $installButton, $installExtendButton, $launchButton, $extendButton, $reuseButton)) {
        $b.Enabled = -not $On
    }
}

function Show-Error([string]$Message) {
    Write-Log "error: $Message"
    [void][Windows.Forms.MessageBox]::Show($form, $Message, $S.ErrorTitle, 'OK', 'Warning')
}

function Search-Tvs {
    $script:SearchedOnce = $true
    Set-Busy $true
    $list.Items.Clear()
    $searchStatus.Text = $S.Searching
    try {
        $tvs = @(Find-Tvs)
        foreach ($tv in $tvs) {
            $item = New-Object Windows.Forms.ListViewItem $tv.Name
            [void]$item.SubItems.Add($tv.Ip)
            [void]$item.SubItems.Add($(if ($tv.DevMode) { $S.DevYes } else { $S.DevNo }))
            $item.Tag = $tv
            [void]$list.Items.Add($item)
        }
        $searchStatus.Text = if ($tvs.Count) { $S.Found -f $tvs.Count } else { $S.NoneFound }
        $ready = @($tvs | Where-Object DevMode)
        if ($ready.Count -eq 1) { $list.Items[[array]::IndexOf($tvs, $ready[0])].Selected = $true }
    } catch {
        $searchStatus.Text = $S.NoneFound
        Write-Log "search: $($_.Exception.Message)"
    } finally { Set-Busy $false }
}

$list.add_SelectedIndexChanged({
        if ($list.SelectedItems.Count) { $ipBox.Text = $list.SelectedItems[0].Tag.Ip; $chooseError.Text = '' }
    })
$searchButton.add_Click({ Search-Tvs })

# Page 2 → 3 : la télé choisie doit être en mode développeur ; si on la
# connaît déjà (clé enregistrée), on passe directement à l'installation.
function Confirm-Tv {
    $ip = $ipBox.Text.Trim()
    if (-not (Test-IpAddress $ip)) { $chooseError.Text = $S.BadIp; return }
    $chooseError.Text = ''
    Set-Busy $true
    try {
        if (-not (Test-TcpPort $ip $TvSshPort)) { $chooseError.Text = $S.NoDevMode -f $ip; return }
        $script:TvIp = $ip
        $script:TvName = if ($list.SelectedItems.Count) { $list.SelectedItems[0].Tag.Name } else { $ip }
        $saved = Read-TvConfig
        if ($saved -and $saved.ip -eq $ip) {
            try { Test-TvConnection; Show-Page 3; return } catch { Write-Log "saved key: $($_.Exception.Message)" }
        }
        $passStatus.Text = ''
        Show-Page 2
    } finally { Set-Busy $false }
}

function Confirm-Passphrase {
    $pass = $passBox.Text.Trim()
    if ($pass -notmatch '^[A-Za-z0-9]{4,16}$') { $passStatus.ForeColor = $ErrorColor; $passStatus.Text = $S.BadPass; return }
    Set-Busy $true
    $passStatus.ForeColor = $Muted
    $passStatus.Text = $S.Connecting
    try {
        Connect-Tv $pass
        $passStatus.Text = $S.Connected
        Show-Page 3
    } catch {
        $passStatus.ForeColor = $ErrorColor
        $passStatus.Text = $_.Exception.Message
    } finally { Set-Busy $false }
}

function Add-LogLine([string]$Line) {
    Write-Log $Line
    $logBox.AppendText($Line + "`r`n")
    Wait-Ui 0
}

$installButton.add_Click({
        $server = $serverBox.Text.Trim()
        if ($server -and $server -notmatch '^[A-Za-z0-9.:/_-]+$') { Show-Error $S.BadServer; return }
        Set-Busy $true
        $progress.Visible = $true
        $logBox.Clear()
        $log = { param($l) Add-LogLine $l }
        try {
            $ipk = Get-OnyxPackage $log
            Install-Onyx $ipk $log
            Add-LogLine $S.Launching
            try { Start-Onyx $server; Add-LogLine $S.Launched } catch { Add-LogLine $_.Exception.Message }
            Show-Page 4
        } catch {
            Add-LogLine $_.Exception.Message
            Show-Error $_.Exception.Message
        } finally {
            $progress.Visible = $false
            Set-Busy $false
        }
    })

$launchButton.add_Click({
        Set-Busy $true
        try { Start-Onyx $serverBox.Text.Trim(); $doneStatus.ForeColor = $OkColor; $doneStatus.Text = $S.Launched }
        catch { $doneStatus.ForeColor = $ErrorColor; $doneStatus.Text = $_.Exception.Message }
        finally { Set-Busy $false }
    })

$extendButton.add_Click({
        Set-Busy $true
        $doneStatus.ForeColor = $Muted
        $doneStatus.Text = $S.Extending
        try { Reset-DevSession; $doneStatus.ForeColor = $OkColor; $doneStatus.Text = $S.Extended }
        catch { $doneStatus.ForeColor = $ErrorColor; $doneStatus.Text = $_.Exception.Message }
        finally { Set-Busy $false }
    })

# Sur la page d'installation aussi : une télé déjà installée n'a besoin que
# de ça pour garder Onyx.
$installExtendButton.add_Click({
        Set-Busy $true
        $logBox.Clear()
        Add-LogLine $S.Extending
        try { Reset-DevSession; Add-LogLine $S.Extended }
        catch { Add-LogLine $_.Exception.Message; Show-Error $_.Exception.Message }
        finally { Set-Busy $false }
    })

# Une télé déjà installée : on reprend sa clé et on va à l'installation (mise
# à jour, réinstallation après expiration de la session) ou à la fin.
$saved = Read-TvConfig
if ($saved) {
    $reuseButton.Text = $S.Reuse -f $(if ($saved.name -and $saved.name -ne $saved.ip) { "$($saved.name) ($($saved.ip))" } else { $saved.ip })
    $reuseButton.Visible = $true
    $reuseButton.add_Click({
            $ipBox.Text = $saved.ip
            $script:SearchedOnce = $true
            Show-Page 1
            Confirm-Tv
        })
}

$nextButton.add_Click({
        switch ($script:Current) {
            0 { Show-Page 1 }
            1 { Confirm-Tv }
            2 { Confirm-Passphrase }
            4 { $form.Close() }
        }
    })
$backButton.add_Click({ if ($script:Current -gt 0) { Show-Page ($script:Current - 1) } })
$passBox.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Enter') { $e.SuppressKeyPress = $true; Confirm-Passphrase } })
$ipBox.add_KeyDown({ param($s, $e) if ($e.KeyCode -eq 'Enter') { $e.SuppressKeyPress = $true; Confirm-Tv } })

$form.add_FormClosing({ param($s, $e) if ($script:Busy) { $e.Cancel = $true } })

$form.add_Shown({
        if (-not $script:Ssh) { Show-Error $S.NoSsh; $form.Close(); return }
        if (-not $Snapshot) { return }
        # Captures de chaque page, sans réseau ni télé.
        $script:SearchedOnce = $true
        foreach ($sample in @(
                [pscustomobject]@{ Ip = '192.168.1.42'; Name = '[LG] webOS TV OLED55C1'; DevMode = $true },
                [pscustomobject]@{ Ip = '192.168.1.57'; Name = 'LG TV'; DevMode = $false })) {
            $item = New-Object Windows.Forms.ListViewItem $sample.Name
            [void]$item.SubItems.Add($sample.Ip)
            [void]$item.SubItems.Add($(if ($sample.DevMode) { $S.DevYes } else { $S.DevNo }))
            [void]$list.Items.Add($item)
        }
        $searchStatus.Text = $S.Found -f 2
        $logBox.Text = ($S.Downloading, ($S.Downloaded -f 'Onyx-1.2.19-webos.ipk'), $S.Sending, $S.Installing) -join "`r`n"
        New-Item -ItemType Directory -Force -Path $Snapshot | Out-Null
        for ($i = 0; $i -lt $pages.Count; $i++) {
            Show-Page $i
            if ($i -eq 3) { $progress.Visible = $true }
            Wait-Ui 200
            $bmp = New-Object Drawing.Bitmap $form.Width, $form.Height
            $form.DrawToBitmap($bmp, (New-Object Drawing.Rectangle 0, 0, $form.Width, $form.Height))
            $bmp.Save((Join-Path $Snapshot "page-$($i + 1).png"))
            $bmp.Dispose()
        }
        $form.Close()
    })

try {
    Write-Log "start (ssh: $($script:Ssh))"
    Show-Page 0
    [void]$form.ShowDialog()
} catch {
    Write-Log "fatal: $($_ | Out-String)"
    [void][Windows.Forms.MessageBox]::Show(($S.Unexpected -f $_.Exception.Message), $S.ErrorTitle, 'OK', 'Error')
}
