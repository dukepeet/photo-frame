<#
Copies new photos from a shared Google Photos album to a photo frame that runs
the Slideshow app (slideshow.digital), with a caption: who added the photo, when
it was taken, and the nearest town.

On a Windows 10 or 11 PC on the same network as the frame:
  powershell -ExecutionPolicy Bypass -File frame-sync.ps1 -Install

That asks for an administrator's OK, the album link, the frame's address and its
Slideshow login. Then it checks for new photos every 30 minutes, whoever is
signed in, and keeps itself up to date from GitHub. It lives in
C:\Program Files\frame-sync, which only administrators can open.
  -Install -Setup  changes the album, address or login
  -Uninstall       removes all of it
  -Check           only reads the album
  no option        syncs once, by hand

Nothing is ever deleted, in the album or on the frame. The album is read through
its share link, which is unofficial: if Google changes the page, this stops with
an error and the frame keeps its photos. Town names: geonames.org, CC BY 4.0.
#>
param(
  [switch]$Install, [switch]$Uninstall, [switch]$Setup, [switch]$Check,
  [string]$Album  = '',   # share link; asked for if not given
  [string]$Frame  = '',   # the frame's network address; asked for if not given
  [string]$Folder = 'album',
  [string]$UpdateUrl = 'https://raw.githubusercontent.com/dukepeet/photo-frame/main/frame-sync.ps1',
  [string]$TownsUrl = 'https://download.geonames.org/export/dump/cities1000.zip',
  [string]$Data   = '',   # where the settings and town list are kept; default: next to this file
  [string]$Log    = '',   # used by the background task
  [switch]$Worker,        # used by the background task, after its update check
  [switch]$Pause          # used when -Install or -Uninstall opens its own window
)
$ErrorActionPreference = 'Stop'; $ProgressPreference = 'SilentlyContinue'
$TaskName = 'Photo frame sync'; $InstallDir = Join-Path $env:ProgramFiles 'frame-sync'
if ($Install) { $Data = $InstallDir } elseif (-not $Data) { $Data = Split-Path -Parent $PSCommandPath }
$SettingsFile = Join-Path $Data 'frame-settings.bin'
$TownFile  = Join-Path $Data 'cities1000.txt'
$Settings = $null
# The background account can't open settings locked to a person's account, so the
# installed ones are locked to this PC instead, and the folder keeps others out.
$Scope = if ($Data -eq $InstallDir) { 'LocalMachine' } else { 'CurrentUser' }

function Say([string]$Text) {
  Write-Host $Text
  if ($Log) { Add-Content $Log "$(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')  $Text" -Encoding UTF8 }
}

# The background task starts the installed copy, which is never overwritten: it
# only fetches the latest version into the update folder and runs that. So a bad
# version can always be replaced by a good one. Installed copies rely on -Worker,
# -Data, -Folder, -Log, the last line of this file and the exit codes:
# 0 = fine, 2 = stopped with an error, 3 = some photos failed. Don't change those.
if ($Log -and -not $Worker) {
  $dir = Join-Path $Data 'update'; [void](New-Item $dir -ItemType Directory -Force)
  $current = Join-Path $dir 'current.ps1'; $previous = Join-Path $dir 'previous.ps1'; $bad = Join-Path $dir 'bad.txt'
  $hash = { param([byte[]]$Bytes) [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash($Bytes)) }
  $run = {
    $version = if (Test-Path $current) { $current } else { $PSCommandPath }
    & "$PSHOME\powershell.exe" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File $version -Worker -Data $Data -Folder $Folder -Log $Log | Out-Null
    $LASTEXITCODE
  }
  if ((Test-Path $Log) -and (Get-Item $Log).Length -gt 1MB) { Move-Item $Log "$Log.old" -Force }
  try {
    [Net.ServicePointManager]::SecurityProtocol = 'Tls12'
    $new = (New-Object Net.WebClient).DownloadData($UpdateUrl); $newHash = & $hash $new
    $using = if (Test-Path $current) { $current } else { $PSCommandPath }
    if ($newHash -ne (& $hash ([IO.File]::ReadAllBytes($using))) -and -not ((Test-Path $bad) -and [IO.File]::ReadAllText($bad) -eq $newHash)) {
      $text = [Text.Encoding]::UTF8.GetString($new); $errors = $null
      [void][Management.Automation.Language.Parser]::ParseInput($text, [ref]$null, [ref]$errors)
      if ($errors -or -not $text.TrimEnd().EndsWith('# end of frame-sync')) { Say 'Update ignored: the new version is incomplete or has syntax errors.' }
      else {
        if (Test-Path $current) { Copy-Item $current $previous -Force }
        [IO.File]::WriteAllBytes($current, $new); Say "Updated to version $($newHash.Substring(0, 8))."
      }
    }
  } catch { Say "Couldn't check for updates: $($_.Exception.GetBaseException().Message)" }
  $code = & $run
  if ($code -notin 0, 2, 3 -and (Test-Path $current)) {
    Say "The latest version doesn't run here, so going back to the one before."
    [IO.File]::WriteAllText($bad, (& $hash ([IO.File]::ReadAllBytes($current))))
    if (Test-Path $previous) { Move-Item $previous $current -Force } else { Remove-Item $current }
    $code = & $run
  }
  exit $code
}

Add-Type -AssemblyName System.Drawing, System.Web.Extensions, System.Security
Add-Type -TypeDefinition @'
using System; using System.Collections.Generic; using System.Globalization; using System.IO;
using System.Net; using System.Net.Security; using System.Security.Cryptography;
public static class FrameSync {
  // The frame's certificate is self-signed, so it is recognised by its fingerprint.
  public static string Pin, Seen; public static bool Learn;
  public static void Start() {
    ServicePointManager.SecurityProtocol = SecurityProtocolType.Tls12;
    ServicePointManager.Expect100Continue = false;
    ServicePointManager.ServerCertificateValidationCallback = (sender, cert, chain, errors) => {
      if (errors == SslPolicyErrors.None) return true;
      using (var sha = SHA256.Create()) Seen = BitConverter.ToString(sha.ComputeHash(cert.GetRawCertData()));
      return Learn || (Pin != null && Seen == Pin);
    };
  }
  class Town { public string Name, Area; public double Lat, Lon, People; public bool District; }
  static List<Town> towns;
  static double Km(Town t, double lat, double lon) {
    double x = (t.Lon - lon) * Math.Cos(lat * Math.PI / 180), y = t.Lat - lat;
    return Math.Sqrt(x * x + y * y) * 111.2;
  }
  public static string Nearest(string file, double lat, double lon) {
    if (towns == null) {
      towns = new List<Town>(); var c = CultureInfo.InvariantCulture;
      foreach (var line in File.ReadLines(file)) {
        var f = line.Split('\t'); if (f.Length < 15) continue;
        towns.Add(new Town { Name = f[1], Lat = double.Parse(f[4], c), Lon = double.Parse(f[5], c),
          District = f[7] == "PPLX", Area = f[8] + "." + f[10] + "." + f[11], People = double.Parse(f[14], c) });
      }
    }
    Town best = null;
    foreach (var t in towns) if (Km(t, lat, lon) < 30 && (best == null || Km(t, lat, lon) < Km(best, lat, lon))) best = t;
    if (best == null || !best.District) return best == null ? null : best.Name;
    Town city = null;  // in a district, name the city it belongs to
    foreach (var t in towns) if (!t.District && t.Area == best.Area && Km(t, lat, lon) < 30 && (city == null || t.People > city.People)) city = t;
    return (city ?? best).Name;
  }
}
'@
[FrameSync]::Start()

function Get-Web([string]$Url) {
  $r = [Net.HttpWebRequest]::Create($Url); $r.Timeout = 30000
  $r.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'; $r.AutomaticDecompression = 'GZip, Deflate'
  $resp = $r.GetResponse()
  try { $m = New-Object IO.MemoryStream; $resp.GetResponseStream().CopyTo($m); @{ Host = $resp.ResponseUri.Host; Bytes = $m.ToArray() } }
  finally { $resp.Close() }
}

function Find-People($Node, $People) {   # album members: id -> first name
  if ($Node -isnot [array]) { return }
  if ($Node.Count -gt 11 -and $Node[0] -is [string] -and $Node[11] -is [array] -and $Node[11].Count -and $Node[11][-1] -is [string]) { $People[$Node[0]] = $Node[11][-1] }
  foreach ($n in $Node) { Find-People $n $People }
}

function Read-Album {
  $page = Get-Web $Album
  if ($page.Host -ne 'photos.google.com') { throw "The album link led to $($page.Host), not Google Photos." }
  $json = New-Object Web.Script.Serialization.JavaScriptSerializer; $json.MaxJsonLength = [int]::MaxValue
  $html = [Text.Encoding]::UTF8.GetString($page.Bytes)
  foreach ($m in [regex]::Matches($html, "(?s)AF_initDataCallback\(\{key: 'ds:\d+'.*?data:(.*?), sideChannel: \{\}\}\);</script>")) {
    $d = $json.DeserializeObject($m.Groups[1].Value)
    if ($d -isnot [array] -or $d.Count -lt 4 -or $d[1] -isnot [array]) { continue }
    $items = @($d[1] | Where-Object { $_ -is [array] -and $_[0] -is [string] -and $_[0].StartsWith('AF1Qip') })
    if (-not $items) { continue }
    if ($d[2]) { Say 'WARNING: the album is longer than one page, so only its first photos are read.' }
    $people = @{}; Find-People $d[3] $people
    foreach ($i in $items) {
      if ($i[-1] -is [Collections.IDictionary] -and $i[-1].ContainsKey('76647426')) { continue }   # video
      $url = $i[1][0]
      if (([uri]$url).Host -notlike '*.googleusercontent.com') { throw "Unexpected photo address in the album: $(([uri]$url).Host)" }
      $taken = ([datetime]'1970-01-01').AddMilliseconds([double]$i[2] + [double]$i[4])   # local time where taken
      $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($i[0]))) -replace '-'
      [pscustomobject]@{ Url = $url; Taken = $taken; Who = $(if ($i[6]) { $people[[string]$i[6][0]] })
        Name = $taken.ToString('yyyyMMdd-HHmmss') + '_' + $hash.Substring(0, 12).ToLower() + '.jpg' }
    }
    return
  }
  throw 'No photos found. The album may be empty, its link may be off, or Google may have changed the page.'
}

function Get-Place([byte[]]$Original) {
  if (-not (Test-Path $TownFile)) { return }
  $img = $null
  try {
    $img = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $Original)), $false, $false)
    $pos = foreach ($tag in 2, 4) {
      $v = $img.GetPropertyItem($tag).Value; $deg = 0.0
      foreach ($k in 0, 1, 2) { $div = [BitConverter]::ToUInt32($v, 8 * $k + 4); if ($div) { $deg += [BitConverter]::ToUInt32($v, 8 * $k) / $div / [math]::Pow(60, $k) } }
      if ([char]$img.GetPropertyItem($tag - 1).Value[0] -in 'S', 'W') { -$deg } else { $deg }
    }
  } catch { return } finally { if ($img) { $img.Dispose() } }   # no location in this photo
  [FrameSync]::Nearest($TownFile, $pos[0], $pos[1])
}

function Add-Caption([byte[]]$Jpeg, [string]$Text) {
  $img = [Drawing.Image]::FromStream((New-Object IO.MemoryStream(, $Jpeg)))
  $bmp = New-Object Drawing.Bitmap $img.Width, $img.Height, ([Drawing.Imaging.PixelFormat]::Format24bppRgb)
  $g = [Drawing.Graphics]::FromImage($bmp)
  try {
    $g.DrawImage($img, 0, 0, $img.Width, $img.Height)
    $g.SmoothingMode = 'AntiAlias'; $g.TextRenderingHint = 'AntiAlias'
    $px = 24 / [math]::Min(1280 / $img.Width, 800 / $img.Height)   # 24 pixels high on the frame's 1280x800 screen
    do {
      $font = New-Object Drawing.Font 'Segoe UI', $px, ([Drawing.FontStyle]::Regular), ([Drawing.GraphicsUnit]::Pixel)
      $size = $g.MeasureString($Text, $font); $px *= 0.92
    } while ($size.Width -gt $img.Width * 0.94)
    $gap = $size.Height * 0.4; $top = $img.Height - $size.Height - $gap
    $g.FillRectangle((New-Object Drawing.SolidBrush ([Drawing.Color]::FromArgb(140, 0, 0, 0))), $gap, $top, $size.Width, $size.Height)
    $g.DrawString($Text, $font, [Drawing.Brushes]::White, $gap, $top)
    $jpg = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object MimeType -eq 'image/jpeg'
    $q = New-Object Drawing.Imaging.EncoderParameters 1
    $q.Param[0] = New-Object Drawing.Imaging.EncoderParameter ([Drawing.Imaging.Encoder]::Quality), ([long]90)
    $out = New-Object IO.MemoryStream; $bmp.Save($out, $jpg, $q); , $out.ToArray()
  } finally { $g.Dispose(); $bmp.Dispose(); $img.Dispose() }
}

function Invoke-Frame([string]$Method, [string]$Path, [byte[]]$Body, [hashtable]$Headers = @{}, [int[]]$Ok = @(200, 201, 204)) {
  $r = [Net.HttpWebRequest]::Create("https://$Frame/webdav/$Path")
  $r.Method = $Method; $r.Timeout = 30000; $r.Proxy = $null
  if ($Settings) { $r.Headers['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($Settings.User):$($Settings.Password)")) }
  foreach ($k in $Headers.Keys) { $r.Headers[$k] = $Headers[$k] }
  try {
    if ($Body) { $r.ContentType = 'image/jpeg'; $r.ContentLength = $Body.Length; $s = $r.GetRequestStream(); $s.Write($Body, 0, $Body.Length); $s.Close() }
    $resp = $r.GetResponse()
  } catch {
    $e = $_.Exception; while ($e -and $e -isnot [Net.WebException]) { $e = $e.InnerException }
    if (-not $e) { throw }
    if ($e.Status -eq 'TrustFailure') { throw "The frame's certificate has changed, so the login wasn't sent. If you reinstalled Slideshow, run -Install -Setup again." }
    if (-not $e.Response) { throw "Can't reach the frame at $Frame. Is it on, and is Slideshow running? ($($e.Message))" }
    $resp = $e.Response
  }
  $status = [int]$resp.StatusCode; $text = (New-Object IO.StreamReader $resp.GetResponseStream()).ReadToEnd(); $resp.Close()
  if ($status -eq 401) { throw 'The frame rejected the login. Run -Install -Setup to enter it again.' }
  if ($status -notin $Ok) { throw "The frame answered $status to $Method." }
  @{ Status = $status; Text = $text }
}

function Get-FrameFiles {   # creates the folder if it isn't there yet
  $r = Invoke-Frame PROPFIND "$Folder/" -Headers @{ Depth = '1' } -Ok 207, 404
  if ($r.Status -eq 404) { [void](Invoke-Frame MKCOL $Folder); return }
  ([xml]$r.Text).SelectNodes("//*[local-name()='href']") | ForEach-Object { [uri]::UnescapeDataString($_.InnerText.TrimEnd('/').Split('/')[-1]) }
}

function Read-Settings {
  if (-not (Test-Path $SettingsFile)) { return }
  $bytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($SettingsFile), $null, $Scope)
  [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
}

function Ask([string]$Question, [string]$Current) {
  $answer = "$(Read-Host $(if ($Current) { "$Question (Enter = $Current)" } else { $Question }))".Trim()
  if ($answer) { $answer } else { $Current }
}

function Start-Setup {
  $saved = Read-Settings
  if (-not $Album) { $script:Album = Ask 'Share link of the Google Photos album' $saved.Album }
  if ($Album -notmatch '^https://photos\.(app\.goo\.gl|google\.com)/') { throw "That isn't a Google Photos share link." }
  Say "Album: $(@(Read-Album).Count) photos"
  if (-not $Frame) { $script:Frame = Ask 'Network address of the frame, for example 192.168.1.50' $saved.Frame }
  if ($Frame -notmatch '^(?:https?://)?([^/:\s]+)(?::(\d+))?') { throw "That isn't a network address." }
  $script:Frame = $Matches[1] + ':' + $(if ($Matches[2] -and $Matches[2] -notin '80', '8080') { $Matches[2] } else { '8443' })
  [FrameSync]::Learn = $true
  try { [void](Invoke-Frame OPTIONS '' -Ok 200, 204, 401, 404) } catch { if ("$_" -notlike '*rejected*') { throw } } finally { [FrameSync]::Learn = $false }
  [FrameSync]::Pin = [FrameSync]::Seen
  $user = Ask 'Slideshow user name' $(if ($saved.User) { $saved.User } else { 'admin' })
  $secret = New-Object Management.Automation.PSCredential $user, (Read-Host 'Slideshow password (hidden)' -AsSecureString)
  $script:Settings = [pscustomobject]@{ Album = $Album; Frame = $Frame; User = $user; Password = $secret.GetNetworkCredential().Password; Pin = [FrameSync]::Pin }
  [void](Get-FrameFiles)   # stops here if the login is wrong
  $bytes = [Text.Encoding]::UTF8.GetBytes(($Settings | ConvertTo-Json))
  [IO.File]::WriteAllBytes($SettingsFile, [Security.Cryptography.ProtectedData]::Protect($bytes, $null, $Scope))
  Say 'Login works. Settings saved, encrypted.'
  if (-not (Test-Path $TownFile) -and (Read-Host 'Download the town list for place names, 11 MB from geonames.org? (y/n)') -eq 'y') {
    $zip = "$TownFile.zip"; [IO.File]::WriteAllBytes($zip, (Get-Web $TownsUrl).Bytes)
    Expand-Archive $zip $Data -Force; Remove-Item $zip
    Say 'Town list saved.'
  }
}

function Install-Task {
  [void](New-Item $InstallDir -ItemType Directory -Force)
  $acl = New-Object Security.AccessControl.DirectorySecurity; $acl.SetAccessRuleProtection($true, $false)
  $allow = { param($Sid, $Rights) New-Object Security.AccessControl.FileSystemAccessRule (New-Object Security.Principal.SecurityIdentifier $Sid), $Rights, 'ContainerInherit, ObjectInherit', 'None', 'Allow' }
  $acl.AddAccessRule((& $allow 'S-1-5-18' 'FullControl')); $acl.AddAccessRule((& $allow 'S-1-5-32-544' 'FullControl'))   # System, Administrators
  $acl.AddAccessRule((& $allow 'S-1-5-19' 'ReadAndExecute'))                                                             # Local Service
  Set-Acl $InstallDir $acl
  $logDir = Join-Path $InstallDir 'log'; $updateDir = Join-Path $InstallDir 'update'
  foreach ($d in $logDir, $updateDir) {   # the only places the background task can write to
    [void](New-Item $d -ItemType Directory -Force)
    $acl = Get-Acl $d; $acl.AddAccessRule((& $allow 'S-1-5-19' 'Modify')); Set-Acl $d $acl
  }
  Get-ChildItem $updateDir -File | Remove-Item   # start again from this copy
  $target = Join-Path $InstallDir 'frame-sync.ps1'
  if ($PSCommandPath -ne $target) { Copy-Item $PSCommandPath $target -Force }
  if ($Setup -or -not (Test-Path $SettingsFile)) { Start-Setup }

  $logFile = Join-Path $logDir 'frame-sync.log'; if (Test-Path $logFile) { Remove-Item $logFile }
  $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$target`" -Folder `"$Folder`" -UpdateUrl `"$UpdateUrl`" -Log `"$logFile`""
  $boot = New-ScheduledTaskTrigger -AtStartup; $boot.Delay = 'PT2M'
  $task = @{
    Action    = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arguments
    Trigger   = $boot, (New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(30) -RepetitionInterval (New-TimeSpan -Minutes 30))
    Principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-19' -LogonType ServiceAccount
    Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1)
  }
  [void](Register-ScheduledTask $TaskName @task -Description 'Copies new album photos to the photo frame.' -Force)
  Say 'Installed. First background run:'
  Start-ScheduledTask $TaskName; $until = (Get-Date).AddMinutes(3)
  do { Start-Sleep 2; $text = @(Get-Content $logFile -Encoding UTF8 -ErrorAction SilentlyContinue) } until ("$($text[-1])" -match '  (Done|ERROR): ' -or (Get-Date) -gt $until)
  if ($text) { $text | ForEach-Object { Say "  $_" } } else { throw 'The background run left no log, so it may not have started.' }
}

function Uninstall-Task {
  if (Get-ScheduledTask $TaskName -ErrorAction SilentlyContinue) { Stop-ScheduledTask $TaskName; Unregister-ScheduledTask $TaskName -Confirm:$false }
  if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
  Say 'Uninstalled. Photos already on the frame stay there.'
}

try {
  if ($Install -or $Uninstall) {
    $me = [Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()
    if (-not $me.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
      $mode = if ($Install) { '-Install' } else { '-Uninstall' }; if ($Setup) { $mode += ' -Setup' }
      foreach ($k in 'Album', 'Frame', 'Folder', 'UpdateUrl', 'TownsUrl') { if ($PSBoundParameters[$k]) { $mode += " -$k `"$($PSBoundParameters[$k])`"" } }
      Start-Process powershell.exe -Verb RunAs -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" $mode -Pause"
      Say 'Carry on in the administrator window.'; exit 0
    }
    if ($Install) { Install-Task } else { Uninstall-Task }
    if ($Pause) { [void](Read-Host 'Press Enter to close') }
    exit 0
  }
  if (-not $Check -and ($Setup -or -not (Test-Path $SettingsFile))) {
    if ($Worker) { throw 'No saved settings. Run -Install -Setup.' }
    Start-Setup
  } elseif ($Settings = Read-Settings) {
    [FrameSync]::Pin = $Settings.Pin
    if (-not $Album) { $Album = $Settings.Album }; if (-not $Frame) { $Frame = $Settings.Frame }
  }
  if ($Check) { if (-not $Album) { throw 'Give the album link with -Album.' }; Say "Album: $(@(Read-Album).Count) photos"; exit 0 }
  $photos = @(Read-Album); $have = @(Get-FrameFiles); $new = @($photos | Where-Object { $_.Name -notin $have }); $failed = 0
  foreach ($p in $new) {
    try {
      $when = $p.Taken.ToString('d MMM yyyy, HH:mm', [Globalization.CultureInfo]::InvariantCulture)
      $text = @($p.Who, $when, (Get-Place (Get-Web "$($p.Url)=d").Bytes) | Where-Object { $_ }) -join "  $([char]0xB7)  "
      $jpeg = Add-Caption (Get-Web "$($p.Url)=w1920-h1920").Bytes $text
      # A temporary name first, so an interrupted transfer never looks finished.
      [void](Invoke-Frame PUT "$Folder/$($p.Name).part" $jpeg)
      [void](Invoke-Frame MOVE "$Folder/$($p.Name).part" -Headers @{ Destination = "https://$Frame/webdav/$Folder/$($p.Name)"; Overwrite = 'T' })
      Say "Sent: $text"
    } catch { $failed++; Say "FAILED $($p.Name): $_" }
  }
  Say "Done: $($new.Count - $failed) new, $($photos.Count - $new.Count) already there, $failed failed"
  exit $(if ($failed) { 3 } else { 0 })
} catch { Say "ERROR: $_"; if ($Pause) { [void](Read-Host 'Press Enter to close') }; exit 2 }
# end of frame-sync
