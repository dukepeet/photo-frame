<#
Copies new photos and videos from shared Google Photos albums to a photo frame
that runs the Slideshow app (slideshow.digital). Photos get a caption: who added
the photo, when it was taken, and the nearest town.

On a Windows 10 or 11 PC on the same network as the frame:
  powershell -ExecutionPolicy Bypass -File frame-sync.ps1 -Install

That asks for an administrator's OK, the frame's address, its Slideshow login and
the web page below or, without one, the link of an album. Then it checks for new
photos every 30 minutes, whoever is signed in, and keeps itself up to date from
GitHub. It lives in C:\Program Files\frame-sync, which only administrators can open.
  -Install -Setup  changes the address, login, web page or album link
  -Uninstall       removes all of it
  -SignIn          signs the frame's Google account in, from any PC (see below)
  -Check           only reads the albums
  no option        syncs once, by hand

With the web page in album-page.gs set up, the albums are the ones on its list.
Anyone given its address can add more or switch any of them off, and the log is
copied to the Google Sheet behind it. The PC then asks the page every minute and
syncs when its answer is new; the page watches the albums for new photos.

Albums can also be shared with a Google account made for the frame instead of
through a link. The PC then reads them signed in as that account and puts them on
the page's list. The sign-in is made with -SignIn, on any PC with Firefox, and gets
to the frame's PC through the page, locked so that only that PC can open it.

It also puts a small page on the frame, album-player.html. Shown in a zone of its
own, it has Slideshow play one album after another, each in full, the newer ones
more often, with short highlights of the last three months in between (see the
README).

What leaves the albums is removed from the frame too, but only what this script
put there. The albums themselves are never changed. They are read the way
Google's own page reads them, which is unofficial: if Google changes that, this
stops with an error and the frame keeps its photos. Town names: geonames.org, CC BY 4.0.
#>
param(
  [switch]$Install, [switch]$Uninstall, [switch]$Setup, [switch]$SignIn, [switch]$Check,
  [string]$Album  = '',   # share link; asked for if there is no web page. When syncing: only this album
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
$MaxSize = 300MB   # for one file; a video this long would hold up the slideshow anyway
$TaskName = 'Photo frame sync'; $InstallDir = Join-Path $env:ProgramFiles 'frame-sync'
if ($Install) { $Data = $InstallDir } elseif (-not $Data) { $Data = Split-Path -Parent $PSCommandPath }
$SettingsFile = Join-Path $Data 'frame-settings.bin'
$TownFile  = Join-Path $Data 'cities1000.txt'
$Settings = $null; $OnlyAlbum = $Album
$AlbumLink = 'https://photos\.(?:app\.goo\.gl|google\.com)/\S+'; $PageLink = '^https://script\.google\.com/\S+/exec$'
# Albums shared with the frame's own Google account. The cookies of its sign-in go to these three servers and nowhere else.
$PhotosUrl = 'https://photos.google.com'; $AccountsUrl = 'https://accounts.google.com'
$PicturesUrl = 'https://photos.fife.usercontent.google.com'   # where the pictures of these albums are. It wants a cookie of its own
$OwnAlbum = '^https://photos\.google\.com/share/(AF1Qip[\w-]+)$'   # what such an album is called on the list. A share link goes on after this
$Google = $null; $GooglePage = $null; $GoogleTrouble = "It has no share link, so it only opens with the frame's Google sign-in."   # the sign-in, what Google's page gives for its calls, and why there is none
# The page that picks what plays. It runs on the frame, whose browser can be from 2015, so only old JavaScript.
# $Player is filled in with the albums, newest first: [name, [photo, [video, seconds], ...]], files in the order taken.
$PlayerFile = "$Folder-player.html"
$Player = @'
<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
  body { margin: 0; overflow: hidden }
  span { display: inline-block; box-sizing: border-box; max-width: 100%; padding: 0 .5em; overflow: hidden; white-space: nowrap; text-overflow: ellipsis;
    font: 70vh/100vh sans-serif; color: #fff; background: rgba(0, 0, 0, .55) }
  span:empty { display: none }
</style></head><body><span id="name"></span><script>
var folder = '{folder}/', photo = 10, since = '{since}', albums = {albums};
var label = document.getElementById('name'), recent = {}, moments = split();
// Kept over a reload, and gone after a restart unless Slideshow is told to keep it. drawn = the highlights, while they play
var state = { album: '', file: '', at: 0, seconds: 0, text: '', seen: [], drawn: null };

function save() { try { localStorage.setItem('state', JSON.stringify(state)); return true } catch (e) { return false } }
function load() { try { return JSON.parse(localStorage.getItem('state')) } catch (e) { return null } }
function find(name) { for (var i = 0; i < albums.length; i++) if (albums[i][0] === name) return albums[i]; return null }

function one(f, name) { return typeof f === 'string' ? [f, photo, name] : [f[0], f[1] || 30, name] }   // [file, seconds, what to call it]

function split() {   // what was taken since then, cut wherever nobody took a picture for half an hour
  var all = [], i, k, f, t, last;
  for (i = 0; i < albums.length; i++) for (k = 0, last = 0; k < albums[i][1].length; k++) {
    f = one(albums[i][1][k], albums[i][0]);
    if (f[0] < since || recent[f[0]] || f[1] > 30) continue;   // no long videos, and once if it is in two albums
    recent[f[0]] = true; t = Date.UTC(f[0].substr(0, 4), f[0].substr(4, 2) - 1, f[0].substr(6, 2), f[0].substr(9, 2), f[0].substr(11, 2), f[0].substr(13, 2));
    if (!last || t - last > 1800000) all.push([]);
    all[all.length - 1].push(f); last = t;
  }
  return all;
}

function draw() {   // twenty of those moments, likelier the more pictures were taken, and by chance one picture of each
  var left = moments.slice(), drawn = [], total, at, i, m;
  while (left.length && drawn.length < 20) {
    for (i = 0, total = 0; i < left.length; i++) total += left[i].length;
    for (i = 0, at = Math.random() * total; i < left.length - 1 && at >= left[i].length; i++) at -= left[i].length;
    m = left.splice(i, 1)[0]; drawn.push(m[Math.floor(Math.random() * m.length)]);
  }
  return drawn.sort(function (a, b) { return a[0] < b[0] ? -1 : 1 });
}

function pick() {   // by chance, the newer the likelier, but none that was among the last half played
  var again = state.drawn;
  state.file = ''; state.drawn = null;
  if (!again && moments.length >= 8 && Math.random() < 0.25) { state.drawn = draw(); return }   // highlights, never twice running
  var half = Math.floor(albums.length / 2), last = state.seen.slice(Math.max(0, state.seen.length - half)), free = [], total = 0, i;
  for (i = 0; i < albums.length; i++) if (last.indexOf(albums[i][0]) < 0) { free.push([albums[i], 1 / (i + 3)]); total += 1 / (i + 3) }
  var at = Math.random() * total;
  for (i = 0; i < free.length - 1 && at >= free[i][1]; i++) at -= free[i][1];
  state.seen = last.concat(free[i][0][0]); state.album = free[i][0][0];
}

function after() {   // the names begin with the time taken, so this holds even if the list has changed meanwhile
  var album = find(state.album), list = state.drawn || (album ? album[1] : []), i, f;
  for (i = 0; i < list.length; i++) {
    f = state.drawn ? list[i] : one(list[i], state.album);
    if (f[0] > state.file && (!state.drawn || recent[f[0]])) return f;
  }
  return null;
}

function next() {
  if (!albums.length) { setTimeout(function () { location.reload() }, 60000); return }
  if (typeof SlideshowAPI === 'undefined') { label.textContent = 'Slideshow: "Allow local API for web pages" is off'; setTimeout(next, 10000); return }
  var f = after();
  if (!f) { pick(); f = after() }
  state.file = f[0]; state.seconds = f[1]; state.at = Date.now();
  label.textContent = state.text = (state.drawn ? 'Friss v\u00e1logat\u00e1s: ' : '') + f[2];
  try { SlideshowAPI.showFile(null, folder + state.file, Math.ceil(state.seconds) + 5) } catch (e) { label.textContent = String(e) }   // 5 more, so nothing else shows in between
  setTimeout(next, state.seconds * 1000);
  if (save() && Date.now() - now > 300000 && !/mp4$/.test(f[0])) setTimeout(function () { location.reload() }, 3000);   // every five minutes, for a new list
}

var old = load(), wait = 0, now = Date.now();
if (old && old.seen) {
  if (now >= old.at && now < old.at + old.seconds * 1000 + 120000 && (old.drawn || find(old.album))) { state = old; label.textContent = old.text; wait = Math.max(0, old.at + old.seconds * 1000 - now) }
  else state.seen = old.seen;   // a new start, so another album
}
setTimeout(next, wait);
</script></body></html>
'@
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

function Get-Web([string]$Url, [string]$Form, [int]$Seconds = 30) {
  $r = [Net.HttpWebRequest]::Create($Url); $r.Timeout = $Seconds * 1000
  $r.UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64)'; $r.AutomaticDecompression = 'GZip, Deflate'
  if ($Form) {
    $b = [Text.Encoding]::ASCII.GetBytes($Form); $r.Method = 'POST'; $r.ContentType = 'application/x-www-form-urlencoded;charset=UTF-8'
    $r.ContentLength = $b.Length; $s = $r.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
  }
  $resp = $r.GetResponse()
  try {
    if ($resp.ContentLength -gt $MaxSize) { throw "It is $([int]($resp.ContentLength / 1MB)) MB, over the limit of $($MaxSize / 1MB) MB." }
    $m = New-Object IO.MemoryStream; $resp.GetResponseStream().CopyTo($m)
    @{ Uri = $resp.ResponseUri; Type = "$($resp.ContentType)"; Bytes = $m.ToArray() }
  } finally { $resp.Close() }
}

function Get-Picture([string]$Url) {   # a photo or video. The ones in an album without a share link need the sign-in
  if (-not $Url.StartsWith("$PicturesUrl/")) { return Get-Web $Url }
  $got = Invoke-Google $Url
  $Google.NoPictures = $got.Uri.GetLeftPart('Authority') -eq $AccountsUrl
  if ($Google.NoPictures) { throw "Google's picture server wants a new sign-in. Make one with -SignIn." }
  if ($got.Status -ne 200) { throw "Google answered $($got.Status)." }
  $got
}

function Get-Video([string]$Url) {   # Google's MP4 copies: 720p suits the frame's screen, then 360p, then its download version
  foreach ($size in $(if ($Url.StartsWith("$PicturesUrl/")) { 'dv' } else { 'm22', 'm18', 'dv' })) {   # there, it refuses the first two
    try { $v = Get-Picture "$Url=$size"; if ($v.Type -like 'video/*') { return , $v.Bytes }; $why = "Google sent $($v.Type)" }
    catch { $why = $_.Exception.GetBaseException().Message }
  }
  if ($why -like '*over the limit*') { throw $why }
  throw "Couldn't get the video; Google may still be processing it. ($why)"
}

function Find-People($Node, $People) {   # album members: id -> first name
  if ($Node -isnot [array]) { return }
  if ($Node.Count -gt 11 -and $Node[0] -is [string] -and $Node[11] -is [array] -and $Node[11].Count -and $Node[11][-1] -is [string]) { $People[$Node[0]] = $Node[11][-1] }
  foreach ($n in $Node) { Find-People $n $People }
}

function ConvertFrom-Js([string]$Text) {   # ConvertFrom-Json can't take answers this big
  $json = New-Object Web.Script.Serialization.JavaScriptSerializer; $json.MaxJsonLength = [int]::MaxValue
  , $json.DeserializeObject($Text)
}

function Read-Album([string]$Link) {
  if ($Link -match $OwnAlbum) { return Read-OwnAlbum $Matches[1] }
  $page = Get-Web $Link
  if ($page.Uri.Host -ne 'photos.google.com') { throw "The album link led to $($page.Uri.Host), not Google Photos." }
  $html = [Text.Encoding]::UTF8.GetString($page.Bytes); $d = $null
  foreach ($m in [regex]::Matches($html, "(?s)AF_initDataCallback\(\{key: 'ds:\d+'.*?data:(.*?), sideChannel: \{\}\}\);</script>")) {
    $try = ConvertFrom-Js $m.Groups[1].Value
    if ($try -is [array] -and $try.Count -ge 4 -and @(Select-Items $try)) { $d = $try; break }
  }
  if (-not $d) { throw 'No photos found. The album may be empty, its link may be off, or Google may have changed the page.' }
  $items = @(Select-Items $d); $people = @{}; Find-People $d[3] $people
  # The page holds only the start of a long album. The rest comes in parts, each
  # with a token for the next one, the way the page itself loads them.
  $seen = @{}
  try {
    while ($d[2]) {
      $token = [string]$d[2]
      if ($seen[$token] -or $seen.Count -ge 500) { throw 'the parts repeat' }; $seen[$token] = $true
      if ("$($page.Uri)" -notmatch '/share/([^/?#]+)[^#]*[?&]key=([^&#]+)') { throw 'its address has no key' }
      $ask = ConvertTo-Json -InputObject @($Matches[1], $token, $null, [uri]::UnescapeDataString($Matches[2])) -Compress
      $form = 'f.req=' + [uri]::EscapeDataString('[[["snAcKc",' + (ConvertTo-Json -InputObject $ask -Compress) + ']]]')
      $text = [Text.Encoding]::UTF8.GetString((Get-Web 'https://photos.google.com/_/PhotosUi/data/batchexecute' $form).Bytes)
      $d = Get-Answer $text 'snAcKc'; $items += @(Select-Items $d)
      if ($d.Count -gt 3) { Find-People $d[3] $people }
    }
  } catch { $script:Partial++; Say "WARNING: only the first $($items.Count) items of this long album could be read: $($_.Exception.GetBaseException().Message)" }
  ConvertTo-Files $items $people
}

function Read-OwnAlbum([string]$Key) {   # one shared with the frame's Google account: all of it comes in such parts
  if (-not $GooglePage) { throw $GoogleTrouble }
  $items = @(); $people = @{}; $token = ''; $seen = @{}
  do {
    $d = Invoke-Rpc 'snAcKc' "[$(Js $Key),$(Js $token),null,null]"
    if ($d -isnot [array] -or $d.Count -lt 4 -or $d[3] -isnot [array]) { throw "Google's answer isn't an album." }
    $items += @(Select-Items $d); Find-People $d[3] $people
    $token = [string]$d[2]
    if ($token) { if ($seen[$token] -or $seen.Count -ge 500) { throw 'The parts of this long album repeat.' }; $seen[$token] = $true }
  } while ($token)
  if (-not $items.Count -and $d[3][21]) { throw "None of its $($d[3][21]) items could be read. Google may have changed the answer." }   # without a count it is empty
  ConvertTo-Files $items $people
}

function Get-Answer([string]$Text, [string]$Id) {   # what Google's page answered to the call with this name
  $row = $null
  if ($Text.IndexOf('[') -ge 0) { $rows = ConvertFrom-Js $Text.Substring($Text.IndexOf('[')); $row = $rows | Where-Object { $_ -is [array] -and $_.Count -gt 2 -and $_[1] -eq $Id } | Select-Object -First 1 }
  if (-not $row -or -not $row[2]) { throw 'Google sent no answer' }
  , (ConvertFrom-Js $row[2])
}

function ConvertTo-Files($Items, $People) {   # what this script needs to know of each item
  foreach ($i in $Items) {
    $url = $i[1][0]
    if (([uri]$url).Host -notlike '*.googleusercontent.com' -and -not $url.StartsWith("$PicturesUrl/")) { throw "Unexpected photo address in the album: $(([uri]$url).Host)" }
    $video = $i[-1] -is [Collections.IDictionary] -and $i[-1].ContainsKey('76647426')
    $taken = ([datetime]'1970-01-01').AddMilliseconds([double]$i[2] + [double]$i[4])   # local time where taken
    $hash = [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::ASCII.GetBytes($i[0]))) -replace '-'
    $seconds = if ($video) { [math]::Round((@($i[-1]['76647426'])[0] -as [double]) / 1000, 1) } else { 0 }
    [pscustomobject]@{ Url = $url; Taken = $taken; Video = $video; Seconds = $seconds; Who = $(if ($i[6]) { $people[[string]$i[6][0]] })
      Name = $taken.ToString('yyyyMMdd-HHmmss') + '_' + $hash.Substring(0, 12).ToLower() + $(if ($video) { '.mp4' } else { '.jpg' }) }
  }
}

function Select-Items($Data) {   # the photos and videos in one part of an album
  if ($Data[1] -is [array]) { foreach ($i in $Data[1]) { if ($i -is [array] -and $i[0] -is [string] -and $i[0].StartsWith('AF1Qip')) { , $i } } }
}

function Get-Count($Items) { "$(@($Items | Where-Object { -not $_.Video }).Count) photos, $(@($Items | Where-Object { $_.Video }).Count) videos" }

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
  $big = $Path -like '*.mp4.part'
  if ($big) {   # sent straight through, on a fresh connection because it can't be repeated on a stale one
    $r.Timeout = 300000; $r.AllowWriteStreamBuffering = $false; $r.ConnectionGroupName = [guid]::NewGuid().ToString(); $r.KeepAlive = $false
  }
  if ($Settings) { $r.Headers['Authorization'] = 'Basic ' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($Settings.User):$($Settings.Password)")) }
  foreach ($k in $Headers.Keys) { $r.Headers[$k] = $Headers[$k] }
  try {
    if ($Body) {
      $r.ContentType = $(if ($big) { 'video/mp4' } elseif ($Path -like '*.html.part') { 'text/html' } else { 'image/jpeg' }); $r.ContentLength = $Body.Length; $s = $r.GetRequestStream()
      for ($at = 0; $at -lt $Body.Length; $at += 64KB) { $s.Write($Body, $at, [math]::Min(64KB, $Body.Length - $at)) }
      $s.Close()
    }
    $resp = $r.GetResponse()
  } catch {
    $e = $_.Exception; while ($e -and $e -isnot [Net.WebException]) { $e = $e.InnerException }
    if (-not $e) { $r.Abort(); throw }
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

function Send-File([string]$Path, [byte[]]$Bytes) {   # under a temporary name first, so an interrupted transfer never looks finished
  [void](Invoke-Frame PUT "$Path.part" $Bytes)
  [void](Invoke-Frame MOVE "$Path.part" -Headers @{ Destination = "https://$Frame/webdav/$Path"; Overwrite = 'T' })
}

function Read-Secret([string]$File) { [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($File), $null, $Scope)) | ConvertFrom-Json }

function Save-Secret([string]$File, $What) {
  [IO.File]::WriteAllBytes("$File.new", [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes(($What | ConvertTo-Json)), $null, $Scope))
  Move-Item "$File.new" $File -Force
}

function Read-Settings { if (Test-Path $SettingsFile) { Read-Secret $SettingsFile } }

# The frame's Google account. What Google allows here is what its own page does in a browser: a sign-in
# is a set of cookies, one of them short-lived and renewed every 10 minutes, and each call is made as the page makes it.
function New-Google { @{ Lock = ''; Cookies = [Collections.Specialized.OrderedDictionary]::new([StringComparer]::Ordinal); Agent = ''; Account = ''; Since = 0; Renewed = 0; NoPictures = $false } }

function Set-SignIn($From) {   # takes over a saved or received sign-in
  $Google.Cookies.Clear()
  foreach ($c in $From.Cookies) { $at = $c.IndexOf('='); $Google.Cookies[$c.Substring(0, $at)] = $c.Substring($at + 1) }
  $Google.Agent = "$($From.Agent)"; $Google.Account = "$($From.Account)"
}

function Get-SignIn { @{ Cookies = @($Google.Cookies.Keys | ForEach-Object { "$_=$($Google.Cookies[$_])" }); Agent = $Google.Agent; Account = $Google.Account } }

function Read-Google {
  $script:Google = New-Google
  $file = Get-StateFile 'google.bin'; if (-not $Log -and -not (Test-Path $file)) { $file = Join-Path $Data 'log\google.bin' }   # by hand on the frame's PC
  if (-not (Test-Path $file)) { return }
  try { $saved = Read-Secret $file; Set-SignIn $saved; foreach ($k in 'Lock', 'Since', 'Renewed', 'NoPictures') { $Google[$k] = $saved.$k } }
  catch { Say "Couldn't open the saved Google sign-in: $_"; $script:Google = New-Google }
}

function Save-Google {   # only the background task keeps it, so that two copies don't renew the same sign-in
  if (-not $Log) { return }
  $all = Get-SignIn; foreach ($k in 'Lock', 'Since', 'Renewed', 'NoPictures') { $all[$k] = $Google[$k] }
  Save-Secret (Get-StateFile 'google.bin') $all
}

function Get-CookieKey([string]$Name, [uri]$From) {   # name, or name@host for one that only that host gets. Copied headers don't say, but these are always such
  if ($Name -match '^(__Secure-)?OSID$|^__Host-') { "$Name@$($From.Authority)" } else { $Name }
}

function Save-Cookies($Response) {   # takes over what Google sets or deletes
  $all = $Response.Headers.GetValues('Set-Cookie'); if (-not $all) { return }
  foreach ($one in [regex]::Split(($all -join ', '), ',\s*(?=[^;,=\s]+=)')) {   # cut between cookies, not inside a date
    $pair = ($one -split ';', 2)[0].Trim(); $at = $pair.IndexOf('='); if ($at -lt 1) { continue }
    $value = $pair.Substring($at + 1); $when = [datetime]::MinValue
    $key = $pair.Substring(0, $at); if ($one -notmatch '(?i);\s*domain=') { $key += "@$($Response.ResponseUri.Authority)" }
    $gone = -not $value -or $one -match '(?i);\s*max-age=0\b' -or ($one -match '(?i);\s*expires=([^;]+)' -and
      [datetime]::TryParse($Matches[1], [Globalization.CultureInfo]::InvariantCulture, 'AdjustToUniversal', [ref]$when) -and $when -lt [DateTime]::UtcNow)
    if ($gone) { $Google.Cookies.Remove($key) } else { $Google.Cookies[$key] = $value }
  }
}

function Invoke-Google([string]$Url, [string]$Body, [string]$Type = 'application/x-www-form-urlencoded;charset=UTF-8', [hashtable]$Headers = @{}) {
  # Like Get-Web, but signed in. Redirects are followed by hand, so that the cookies go only where they belong.
  for ($hop = 0; $hop -lt 8; $hop++) {
    $r = [Net.HttpWebRequest]::Create($Url); $r.Timeout = 120000; $r.AllowAutoRedirect = $false
    $r.UserAgent = $Google.Agent; $r.AutomaticDecompression = 'GZip, Deflate'
    $server = $r.RequestUri.GetLeftPart('Authority'); $ours = $server -in $PhotosUrl, $AccountsUrl, $PicturesUrl
    if ($ours) {
      $own = "@$($r.RequestUri.Authority)"
      $r.Headers['Cookie'] = @($Google.Cookies.Keys | Where-Object { -not $_.Contains('@') -or $_.EndsWith($own) } | ForEach-Object { "$(($_ -split '@')[0])=$($Google.Cookies[$_])" }) -join '; '
      if ($Body -or $server -eq $PicturesUrl) { $r.Referer = "$PhotosUrl/" }
    }
    foreach ($k in $Headers.Keys) { $r.Headers[$k] = $Headers[$k] }
    try {
      if ($Body) {
        $b = [Text.Encoding]::UTF8.GetBytes($Body); $r.Method = 'POST'; $r.ContentType = $Type
        $r.ContentLength = $b.Length; $s = $r.GetRequestStream(); $s.Write($b, 0, $b.Length); $s.Close()
      }
      $resp = $r.GetResponse()
    } catch {
      $e = $_.Exception; while ($e -and $e -isnot [Net.WebException]) { $e = $e.InnerException }
      if (-not $e -or -not $e.Response) { throw "Can't reach $($r.RequestUri.Host): $($_.Exception.GetBaseException().Message)" }
      $resp = $e.Response
    }
    try {
      if ($ours) { Save-Cookies $resp }
      if ([int]$resp.StatusCode -in 300..399 -and $resp.Headers['Location'] -and -not $Body) { $Url = "$(New-Object Uri $r.RequestUri, $resp.Headers['Location'])"; continue }
      if ($resp.ContentLength -gt $MaxSize) { throw "It is $([int]($resp.ContentLength / 1MB)) MB, over the limit of $($MaxSize / 1MB) MB." }
      $m = New-Object IO.MemoryStream; $resp.GetResponseStream().CopyTo($m)
      return @{ Status = [int]$resp.StatusCode; Uri = $r.RequestUri; Type = "$($resp.ContentType)"; Bytes = $m.ToArray() }
    } finally { $r.Abort(); $resp.Close() }
  }
  throw 'Too many redirects.'
}

function Open-Google {   # opens Google Photos signed in, for the values its calls need. Says if the sign-in is over; $GoogleTrouble has the reason if it doesn't open
  $script:GooglePage = $null; $script:GoogleTrouble = 'The frame has no Google sign-in yet. Make one with -SignIn.'
  if (-not $Google.Cookies.Count) { return $true }
  try { $got = Invoke-Google "$PhotosUrl/" } catch { $script:GoogleTrouble = "$_"; return $false }
  $server = $got.Uri.GetLeftPart('Authority')
  if ($server -eq $PhotosUrl -and $got.Status -ne 200) { $script:GoogleTrouble = "Google Photos answered $($got.Status)."; return $false }
  $text = [Text.Encoding]::UTF8.GetString($got.Bytes); $found = @{}
  if ($server -eq $PhotosUrl) {
    foreach ($k in 'SNlM0e', 'FdrFJe', 'cfb2h', 'eptZe', 'oPEP7c') {   # the token for calls, two values that go with them, their path, and the account
      if ($text -cmatch ('"' + $k + '"\s*:\s*"((?:[^"\\]|\\.)*)"')) { $found[$k] = ConvertFrom-Js ('"' + $Matches[1] + '"') }
    }
  }
  if (-not $found.SNlM0e) { $script:GoogleTrouble = "The frame's Google sign-in is over. Make a new one with -SignIn."; return $true }
  if ($found.oPEP7c) { $Google.Account = $found.oPEP7c }
  $script:GooglePage = $found; $false
}

function Update-SignIn {   # renews the short-lived cookie, as an open Google page does. If that is refused, the next sync finds out what it means
  if (-not $Google.Cookies.Count -or (Get-Minutes) - $Google.Renewed -lt 10) { return }
  try { [void](Invoke-Google "$AccountsUrl/RotateCookies" '[000,"-0000000000000000000"]' 'application/json' @{ Origin = $AccountsUrl }) } catch { return }   # no network: in a minute again
  $Google.Renewed = Get-Minutes; Save-Google
}

function Js($Value) { if ("$Value" -eq '') { 'null' } else { ConvertTo-Json -InputObject ([string]$Value) -Compress } }

function Invoke-Rpc([string]$Id, [string]$Ask) {   # one call the way Google's page makes it. $Ask is JSON
  $path = if ($GooglePage.eptZe) { $GooglePage.eptZe } else { '/_/PhotosUi/' }
  $query = "rpcids=$Id&source-path=%2F&pageId=none&f.sid=" + [uri]::EscapeDataString("$($GooglePage.FdrFJe)") + '&bl=' + [uri]::EscapeDataString("$($GooglePage.cfb2h)")
  $form = 'f.req=' + [uri]::EscapeDataString("[[[$(Js $Id),$(Js $Ask),null,`"generic`"]]]") + '&at=' + [uri]::EscapeDataString($GooglePage.SNlM0e) + '&'
  $got = Invoke-Google "$PhotosUrl${path}data/batchexecute?$query" $form -Headers @{ 'X-Same-Domain' = '1'; Origin = $PhotosUrl }
  if ($got.Status -ne 200) { throw "Google answered $($got.Status)." }
  , (Get-Answer ([Text.Encoding]::UTF8.GetString($got.Bytes)) $Id)
}

function Read-Shared {   # the albums in the frame's Google account
  $token = ''; $seen = @{}
  do {
    $d = Invoke-Rpc 'Z5xsfc' "[$(Js $token),null,null,null,1,null,null,100,[2],5]"
    if ($d -isnot [array] -or ($d.Count -and $null -ne $d[0] -and $d[0] -isnot [array])) { throw "Google's answer isn't a list of albums." }
    if (-not $d.Count) { return }
    foreach ($a in $d[0]) {
      if ($a -isnot [array] -or "$($a[0])" -notmatch '^AF1Qip[\w-]+$') { throw "Google's list has something in it that isn't an album." }
      $about = if ($a[-1] -is [Collections.IDictionary]) { $a[-1]['72930366'] }
      @{ id = $a[0]; name = $(if ($about -is [array] -and $about.Count -gt 1) { "$($about[1])" } else { '' }) }
    }
    $token = if ($d.Count -gt 1) { [string]$d[1] } else { '' }
    if ($token) { if ($seen[$token] -or $seen.Count -ge 50) { throw "The parts of Google's list repeat." }; $seen[$token] = $true }
  } while ($token)
}

function Send-Shared($Answer) {   # tells the page what is shared with the frame's Google account, so that it is on the list. Returns the page's new answer
  try {
    if (Open-Google) { Say "$GoogleTrouble Until then nothing new comes from the albums shared with it."; return Invoke-Page @{ shared = @{ account = $Google.Account; ok = $false } } }
    if (-not $GooglePage) { Say "Couldn't open Google Photos: $GoogleTrouble"; return $Answer }
    $albums = @(Read-Shared)
    # One that is on but not in Google's list only comes off if it can't be opened either, in case the list came back short.
    foreach ($a in $Answer.albums) {
      if ($a.link -notmatch $OwnAlbum -or @($albums | Where-Object { $_.id -ceq $Matches[1] }).Count) { continue }
      $id = $Matches[1]; try { [void]@(Read-OwnAlbum $id); $albums += @{ id = $id; name = $a.name } } catch { }
    }
    Invoke-Page @{ shared = @{ account = $Google.Account; ok = -not $Google.NoPictures; albums = $albums } }
  } catch { Say "Couldn't update the list of albums shared with the frame: $_"; $Answer }
}

# The lock for sending a sign-in through the page: anyone can close it, only the PC that made it can open it.
function New-Lock([string]$Xml) { $rsa = New-Object Security.Cryptography.RSACng 2048; if ($Xml) { $rsa.FromXmlString($Xml) }; $rsa }

function Lock-Text([string]$Lock, [string]$Text) {
  $aes = [Security.Cryptography.Aes]::Create(); $mac = New-Object Security.Cryptography.HMACSHA256   # each with a new key
  $b = [Text.Encoding]::UTF8.GetBytes($Text); $body = [byte[]]($aes.IV + $aes.CreateEncryptor().TransformFinalBlock($b, 0, $b.Length))
  $keys = (New-Lock ([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Lock.Substring(1))))).Encrypt([byte[]]($aes.Key + $mac.Key), [Security.Cryptography.RSAEncryptionPadding]::OaepSHA256)
  's' + [Convert]::ToBase64String([byte[]]($keys + $mac.ComputeHash($body) + $body))
}

function Unlock-Text([string]$Xml, [string]$Locked) {
  $all = [Convert]::FromBase64String($Locked.Substring(1)); $keys = (New-Lock $Xml).Decrypt([byte[]]$all[0..255], [Security.Cryptography.RSAEncryptionPadding]::OaepSHA256)
  $body = [byte[]]$all[288..($all.Length - 1)]; $mac = New-Object Security.Cryptography.HMACSHA256 (, [byte[]]$keys[32..($keys.Length - 1)])
  if ([BitConverter]::ToString($mac.ComputeHash($body)) -ne [BitConverter]::ToString([byte[]]$all[256..287])) { throw 'It was changed on the way.' }
  $aes = [Security.Cryptography.Aes]::Create(); $aes.Key = [byte[]]$keys[0..31]; $aes.IV = [byte[]]$body[0..15]
  [Text.Encoding]::UTF8.GetString($aes.CreateDecryptor().TransformFinalBlock($body, 16, $body.Length - 16))
}

function Receive-SignIn($Answer) {   # puts this PC's lock on the page, and takes a sign-in waiting there. Returns the page's new answer
  if (-not $Answer.PSObject.Properties['lock']) { return $Answer }   # an older page
  if (-not $Google.Lock) { $Google.Lock = (New-Lock).ToXmlString($true); Save-Google }
  $lock = 'k' + [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes((New-Lock $Google.Lock).ToXmlString($false)))
  if ($Answer.lock -cne $lock) { $Answer = Invoke-Page @{ lock = $lock } }
  if (-not $Answer.signin) { return $Answer }
  $old = Get-SignIn; $result = 'ok'
  try {
    Set-SignIn (Unlock-Text $Google.Lock $Answer.signin | ConvertFrom-Json)
    if (Open-Google) { throw 'Google no longer accepts it.' }
    if (-not $GooglePage) { Set-SignIn $old; return $Answer }   # Google can't be reached, so in a minute again
    $Google.Since = $Google.Renewed = Get-Minutes; $Google.NoPictures = $false; Save-Google
    Say "New Google sign-in, as $($Google.Account)."
  } catch { Set-SignIn $old; $result = "$_"; Say "The new Google sign-in can't be used: $_" }
  Invoke-Page @{ taken = $result }
}

function Read-Headers([string]$How) {   # request headers copied in the browser: the name of the server, the cookies, and the browser's own name
  Write-Host "`
$How"
  [void](Read-Host 'Paste NOTHING here. Once they are copied, just press Enter')
  if (-not [Console]::IsInputRedirected) {   # if they were pasted after all, the other lines mustn't reach the next question, or the shell
    for ($quiet = 0; $quiet -lt 5; $quiet++) { while ([Console]::KeyAvailable) { [void][Console]::ReadKey($true); $quiet = 0 }; Start-Sleep -Milliseconds 100 }
  }
  $text = "$(Get-Clipboard -Raw)"; cmd /c 'echo off | clip' | Out-Null   # and off the clipboard again
  $h = @{ Server = ''; Agent = ''; Cookies = @() }
  if ($text -match '(?im)^\s*Host:\s*(\S+)') { $h.Server = $Matches[1] }
  if ($text -match '(?im)^\s*User-Agent:\s*(.+?)\s*$') { $h.Agent = $Matches[1] }
  if ($text -match '(?im)^\s*Cookie:\s*(.+?)\s*$') { $h.Cookies = @($Matches[1] -split ';\s*' | Where-Object { $_.IndexOf('=') -gt 0 }) }
  $h
}

function Start-SignIn {   # on any PC: takes the sign-in over from Firefox and sends it to the frame's PC
  $saved = try { Read-Settings } catch { }
  $page = Ask 'Address of the web page for adding albums, ending in /exec' $saved.Page
  if ($page -notmatch $PageLink) { throw "That isn't the web page's address." }
  $script:Settings = [pscustomobject]@{ Page = $page; Key = Ask 'Key from the Laptop tab of its sheet' $saved.Key }
  $there = Invoke-Page -What lock
  if (-not $there.PSObject.Properties['lock']) { throw 'The web page is an older version. Put the current album-page.gs there first (see the README).' }
  if (-not $there.lock) { throw "The frame's PC hasn't been in touch with this version of the page yet. Try again when it has been on for half an hour." }
  $script:Google = New-Google
  Write-Host "`
Open a PRIVATE window in FIREFOX. Sign-ins made in Chrome or Edge only work in the browser itself."
  Write-Host "Sign in to photos.google.com as the frame's account, not yours, and open an album shared with it."
  foreach ($server in [uri]$PhotosUrl, [uri]$PicturesUrl) {   # each has a cookie of its own
    $pictures = "$server" -eq "$([uri]$PicturesUrl)"
    for ($n = 1; ; $n++) {
      $h = Read-Headers $(if ($pictures) { "The same for the pictures: right-click a line whose domain is $($server.Host),`
then Copy Value > Copy Request Headers." }
        else { "Press F12, open the Network tab, tick Disable Cache and reload the page. Right-click a line`
whose domain is $($server.Host), then Copy Value > Copy Request Headers." })
      $use = @($h.Cookies | Where-Object { -not $pictures -or $_ -match '^(__Secure-)?OSID=' })
      $why = if ($h.Server -and $h.Server -ne $server.Host) { "that line's domain was $($h.Server)" } elseif (-not $use) { "there was no sign-in in it. A line marked cached has none" }
      if (-not $why) { break }
      if ($n -ge 4) { throw 'Stopped. Nothing was sent.' }
      Write-Host "Try another line: $why."
    }
    foreach ($c in $use) { $at = $c.IndexOf('='); $Google.Cookies[(Get-CookieKey $c.Substring(0, $at).Trim() $server)] = $c.Substring($at + 1) }
    if ($pictures) { continue }
    $Google.Agent = $h.Agent
    [void](Open-Google); if (-not $GooglePage) { throw "These headers don't sign in: $GoogleTrouble Nothing was sent." }
    Write-Host "`
Signed in as $($Google.Account)."
    if ("$(Read-Host "Is this the frame's own account, not yours? (y/n)")" -notmatch '^\s*y') { throw 'Stopped. Nothing was sent.' }
  }
  $albums = @(Read-Shared); $first = $null
  foreach ($a in $albums) { $first = @(Read-OwnAlbum $a.id)[0]; if ($first) { break } }
  if ($first) { [void](Get-Picture "$($first.Url)=w200-h200") }   # stops here if the pictures don't open
  Write-Host "`
This works. Albums shared with the frame: $($albums.Count)$(if ($albums.Count) { " ($(@($albums | ForEach-Object { $_.name }) -join ', '))" })"
  [void](Read-Host 'Close the private window WITHOUT signing out, so that only the frame uses this sign-in. Then press Enter')
  [void](Invoke-Page @{ signin = Lock-Text $there.lock (Get-SignIn | ConvertTo-Json) })
  Write-Host "Sent. Waiting for the frame's PC to take it..."
  $until = (Get-Date).AddMinutes(4)
  do {
    Start-Sleep 10; $there = Invoke-Page -What lock
    if (-not $there.waiting) { if ($there.result -eq 'ok') { Write-Host "Done, the frame's PC has it." } else { throw "The frame's PC couldn't use it: $($there.result)" }; return }
  } until ((Get-Date) -gt $until)
  Write-Host "It isn't on now. It takes the sign-in when it is next on; there is nothing more to do here."
}

function Invoke-Page([hashtable]$Send, [string]$What) {   # reads the album list from the web page, or sends it something: one name and what goes with it
  $form = 'key=' + [uri]::EscapeDataString($Settings.Key)
  # Now and then the page reads the albums before it answers, which takes longer.
  $bytes = if ($Send) {
    $name = @($Send.Keys)[0]; $value = if ($Send[$name] -is [string]) { $Send[$name] } else { ConvertTo-Json -InputObject $Send[$name] -Depth 5 -Compress }
    (Get-Web $Settings.Page "$form&$name=$([Net.WebUtility]::UrlEncode($value))" -Seconds 120).Bytes
  } else { (Get-Web "$($Settings.Page)?$form$(if ($What) { "&what=$What" })" -Seconds 120).Bytes }
  try { $answer = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json } catch { throw "It didn't answer as expected. Is it deployed with access for Anyone?" }
  if ($answer.error) { throw "It answered: $($answer.error)." }
  $answer
}

function Read-Page {   # the page's answer, once the album given at setup is on its list. From then on the list decides
  $answer = Invoke-Page
  if ($Settings.Album -and $answer.PSObject.Properties['main'] -and $answer.main -cne $Settings.Album) { $answer = Invoke-Page @{ main = $Settings.Album } }
  if (-not $answer.PSObject.Properties['albums']) { throw 'It sent no list.' }
  $answer
}

function Get-Albums($Answer) {   # name -> share link: the albums switched on on the web page or, without a page, the one given at setup
  $list = [ordered]@{}; $script:MainAlbum = ''
  if ($OnlyAlbum) { $list['album'] = $OnlyAlbum; return $list }
  # An older page can't put the album given at setup on its list, so then it stays on here.
  if ($Settings.Album -and (-not $Answer -or $Answer.main -cne $Settings.Album)) { $list['main album'] = $Settings.Album; $script:MainAlbum = 'main album' }
  foreach ($a in $Answer.albums) {
    if ($a.link -notmatch "^$AlbumLink$" -or $list.Values -contains $a.link) { continue }
    $name = "$($a.name)"; while (-not $name -or $list.Contains($name)) { $name += ' +' }; $list[$name] = $a.link
    if ($(if ($a.PSObject.Properties['main']) { $a.main } else { $a.link -ceq $Settings.Album })) { $script:MainAlbum = $name }
  }
  $list
}

function Get-StateFile([string]$Name) { Join-Path $(if ($Log) { Split-Path -Parent $Log } else { $Data }) $Name }

function Get-Minutes { [long]([DateTime]::UtcNow - [datetime]'1970-01-01').TotalMinutes }

function Read-Times([string]$File) {   # file name -> minutes since 1970
  $times = @{}
  if (Test-Path $File) { foreach ($line in [IO.File]::ReadAllLines($File)) { $at, $name = $line -split ' ', 2; if ($name) { $times[$name] = [long]$at } } }
  $times
}

function Get-Arrivals([string[]]$Listed, [string[]]$Have) {   # when each one first turned up in an album. 0 = it was on the frame before this was kept
  $file = Get-StateFile 'arrived.txt'; $old = Read-Times $file; $now = Get-Minutes; $times = @{}
  foreach ($name in $Listed) { if ($name) { $times[$name] = $now } }
  foreach ($name in $Have) { if ($name) { $times[$name] = 0 } }
  foreach ($name in @($times.Keys)) { if ($old.ContainsKey($name)) { $times[$name] = $old[$name] } }
  [IO.File]::WriteAllLines($file, [string[]]@($times.Keys | Sort-Object | ForEach-Object { "$($times[$_]) $_" }))
  $times
}

function Read-Lists {   # album name -> what was in it when it was last read in full, as "file<tab>seconds"
  $file = Get-StateFile 'albums.txt'; $lists = @{}
  if (Test-Path $file) { foreach ($line in [IO.File]::ReadAllLines($file)) { $name, $entry = $line -split "`t", 2; if ($entry) { if (-not $lists[$name]) { $lists[$name] = New-Object Collections.ArrayList }; [void]$lists[$name].Add($entry) } } }
  $lists
}

function Update-Player($Lists, $There, $Arrived, [string]$Main) {   # tells the frame's page what there is to play. The main album is played month by month, like so many albums
  [IO.File]::WriteAllLines((Get-StateFile 'albums.txt'), [string[]]@($Lists.Keys | Sort-Object | ForEach-Object { $name = $_; $Lists[$name] | ForEach-Object { "$name`t$_" } }))
  $months = [Globalization.CultureInfo]'hu-HU'; $any = [Globalization.CultureInfo]::InvariantCulture
  $plays = foreach ($name in $Lists.Keys) {
    $files = [string[]]@($Lists[$name] | Where-Object { $There[($_ -split "`t")[0]] } | Select-Object -Unique)
    [Array]::Sort($files, [StringComparer]::Ordinal)
    foreach ($part in @($files | Group-Object { if ($name -ceq $Main) { $_.Substring(0, 6) } else { '' } })) {
      $label = if ($part.Name) { "$name, " + [datetime]::ParseExact($part.Name, 'yyyyMM', $any).ToString('yyyy. MMMM', $months) } else { $name }
      [pscustomobject]@{ Label = $label; Files = @($part.Group); Last = $part.Group[-1]; Arrived = ($part.Group | ForEach-Object { $Arrived[($_ -split "`t")[0]] } | Measure-Object -Maximum).Maximum }
    }
  }
  $text = @($plays | Where-Object { $_ } | Sort-Object Arrived, Last -Descending | ForEach-Object {
    $files = $_.Files | ForEach-Object { $file, $seconds = $_ -split "`t"; if ($file -like '*.mp4') { "[`"$file`",$seconds]" } else { "`"$file`"" } }
    "[$(ConvertTo-Json -InputObject ([string]$_.Label) -Compress),[$($files -join ',')]]"
  }) -join ",`n"
  # Album names can come from anyone, so nothing in them may end the script. This also keeps the page free of accents.
  $text = [regex]::Replace("[$text]", '[^\n\x20-\x7e]|[<>&]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
  $page = $Player.Replace("`r", '').Replace('{folder}', $Folder).Replace('{since}', (Get-Date).AddDays(-90).ToString('yyyyMMdd', $any)).Replace('{albums}', $text)
  $old = Invoke-Frame GET $PlayerFile -Ok 200, 404
  if ($old.Status -eq 200 -and $old.Text -ceq $page) { return }
  Send-File $PlayerFile ([Text.Encoding]::ASCII.GetBytes($page)); Say "Told the frame what to play: $(@($plays | Where-Object { $_ }).Count) albums, the main one counted by months"
}

function Read-Albums($Albums) {   # everything in the albums. $Partial counts what couldn't be read in full, $Lists has what is in each
  $script:Partial = 0; $broken = 0; $before = Read-Lists; $script:Lists = @{}
  foreach ($name in @($Albums.Keys)) {
    $key = $name -replace '\s', ' '; if ($before[$key]) { $Lists[$key] = $before[$key] }; $cut = $Partial   # one that can't be read in full plays as it last was
    try { $found = @(Read-Album $Albums[$name]); if ($cut -eq $Partial -or -not $Lists[$key]) { $Lists[$key] = @($found | ForEach-Object { "$($_.Name)`t$($_.Seconds)" }) }; if ($Check -or $Albums.Count -gt 1) { Say "${name}: $(Get-Count $found)" }; $found }
    catch { $broken++; Say "FAILED ${name}: $_" }
  }
  if ($broken -and $broken -eq $Albums.Count) { throw 'No album could be read.' }   # no albums at all is fine: they can all be off
  $script:Partial += $broken
}

function Sync-Frame($Albums, [string[]]$Have) {   # makes the frame match the albums. $Have: what is on it now
  $items = @(Read-Albums $Albums); $names = @{}; $sent = 0; $skipped = 0; $removed = 0; $failed = 0
  $all = @($items | Where-Object { -not $names[$_.Name] -and ($names[$_.Name] = $true) })   # an item can be in two albums
  $new = @($all | Where-Object { $_.Name -notin $Have } | Sort-Object Video, Taken)         # photos first, as videos take longer
  $arrived = Get-Arrivals @($all | ForEach-Object { $_.Name }) $Have
  foreach ($p in $new) {
    try {
      $when = $p.Taken.ToString('d MMM yyyy, HH:mm', [Globalization.CultureInfo]::InvariantCulture)
      $place = if (-not $p.Video) { Get-Place (Get-Picture "$($p.Url)=d").Bytes }
      $text = @($p.Who, $when, $place | Where-Object { $_ }) -join "  $([char]0xB7)  "
      if ($p.Video) { $bytes = Get-Video $p.Url; $text = "video  $([char]0xB7)  $text" } else { $bytes = Add-Caption (Get-Picture "$($p.Url)=w1920-h1920").Bytes $text }
      Send-File "$Folder/$($p.Name)" $bytes
      Say "Sent: $text"
      $sent++; $Have += $p.Name
    } catch {
      if ("$_" -like '*over the limit*') { $skipped++; Say "Skipped $($p.Name): $_" }   # trying again soon wouldn't help
      else { $failed++; Say "FAILED $($p.Name): $_" }
    }
  }
  if (-not $OnlyAlbum) {
    $there = @{}; foreach ($n in $Have) { if ($n) { $there[$n] = $true } }
    try { Update-Player $Lists $there $arrived ($MainAlbum -replace '\s', ' ') } catch { $failed++; Say "FAILED to tell the frame what to play: $_" }   # before anything is removed
    $gone = @($Have | Where-Object { $_ -match '^\d{8}-\d{6}_[0-9a-f]{12}\.(jpg|mp4)(\.part)?$' -and -not $names[$_] })   # only names this script gives
    if ($Partial -and $gone) { Say 'Nothing removed this time, because not every album could be read in full.'; $gone = @() }
    foreach ($name in $gone) {
      try {
        [void](Invoke-Frame DELETE "$Folder/$name" -Ok 200, 202, 204, 404); $removed++
        $when = [datetime]::ParseExact($name.Substring(0, 15), 'yyyyMMdd-HHmmss', [Globalization.CultureInfo]::InvariantCulture)
        Say "Removed: $(if ($name -like '*.mp4*') { 'video' } else { 'photo' }) from $($when.ToString('d MMM yyyy, HH:mm', [Globalization.CultureInfo]::InvariantCulture))"
      } catch { $failed++; Say "FAILED to remove ${name}: $_" }
    }
  }
  Say "Done: $sent new, $($all.Count - $new.Count) already there, $removed removed, $failed failed$(if ($skipped) { ", $skipped too big" })"
  $script:code = if ($failed + $Partial) { 3 } else { 0 }
}

# The background task's part. Every minute it asks the web page for its answer, and
# syncs when that is new. It also syncs once a day, and every 30 minutes when the
# last sync didn't fully work or when the answer can't show new photos: without a
# page, while the page has no checksum for an album, or once the frame has a Google
# sign-in, as the page can't see the albums shared with it. After 28 minutes it
# stops, and the task starts it again with a fresh update check.
function Watch-Page {
  $file = Join-Path (Split-Path -Parent $Log) 'last.txt'; $until = (Get-Date).AddMinutes(28); $misses = 0
  $last = @{ Seen = ''; At = 0; Clean = $false; Trouble = '' }   # the answer last synced, when, whether that fully worked, and what is known to be off
  try { $saved = [IO.File]::ReadAllText($file) | ConvertFrom-Json; foreach ($k in 'Seen', 'At', 'Clean', 'Trouble') { $last[$k] = $saved.$k } } catch { }   # none yet
  $save = { [IO.File]::WriteAllText($file, ($last | ConvertTo-Json)) }
  # With this script's own text in it, a new version syncs once too, and so does a new Google sign-in.
  $mark = { if ($answer) { Get-Hash ([IO.File]::ReadAllText($PSCommandPath) + ($answer | ConvertTo-Json -Depth 5 -Compress) + $Google.Since) } else { 'no page' } }
  Read-Google
  while ($true) {
    $step = 'page'; $answer = $null
    try {
      Update-SignIn   # even while the page or the frame is away
      if ($Settings.Page) { $answer = Receive-SignIn (Read-Page) }
      $misses = 0; $step = 'frame'; $seen = & $mark
      $blind = -not $answer -or $Google.Cookies.Count -or @($answer.albums | Where-Object { -not $_.sum }).Count
      $now = Get-Minutes
      if ($seen -ne $last.Seen -or $now - $last.At -ge $(if ($blind -or -not $last.Clean) { 30 } else { 1440 })) {
        $have = @(Get-FrameFiles)   # first, so that nothing is asked of Google while the frame is off
        $step = 'sync'
        if ($answer -and $Google.Cookies.Count) { $answer = Send-Shared $answer; $seen = & $mark }
        $last = @{ Seen = $seen; At = $now; Clean = $false; Trouble = '' }; $told = $Google.NoPictures
        try { Sync-Frame (Get-Albums $answer) $have } finally {
          if ($Google.Cookies.Count) { Save-Google }
          if ($Google.NoPictures -and -not $told) { try { [void](Invoke-Page @{ shared = @{ account = $Google.Account; ok = $false } }) } catch { } }   # so the page says so at once
        }
        $last.Clean = $code -eq 0; & $save; Send-Log
      } elseif ($last.Trouble) { $last.Trouble = ''; & $save }
    } catch {
      if ($step -eq 'page') { $misses++ }
      # The page or the frame being away is written down once, and the page only after 10 minutes. It is tried again every minute.
      if ($step -eq 'sync' -or ($last.Trouble -ne $step -and ($step -eq 'frame' -or $misses -eq 10 -or -not $last.At))) {
        Say "ERROR: $(if ($step -eq 'page') { "Couldn't read the album list from the web page. " })$_"
        $script:code = 2; if ($step -ne 'sync') { $last.Trouble = $step }; & $save; if ($step -ne 'page') { Send-Log }
      }
    }
    if ((Get-Date) -ge $until) { return }
    Start-Sleep 60
  }
}

function Get-Hash([string]$Text) { [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($Text))) }

function Send-Log {   # copies the log to the sheet when this run differs from the last one copied, and once a day as a sign of life
  if (-not ($Settings.Page -and (Test-Path $Log))) { return }
  try {
    $tail = @(Get-Content $Log -Encoding UTF8 -Tail 400 | ForEach-Object { "$_" }); $run = @()
    for ($i = $tail.Count - 1; $i -ge 0; $i--) {   # back to the end of the run before, so what the updater wrote counts too
      $line = $tail[$i] -replace '^\S+ \S+  '
      if ($run.Count -and $line -match '^(Done|ERROR): ') { break }; $run = @($line) + $run
    }
    $now = (Get-Date -Format 'yyyy-MM-dd') + ' ' + (Get-Hash ($run -join "`n"))
    $mark = Join-Path (Split-Path -Parent $Log) 'sent.txt'
    if ((Test-Path $mark) -and [IO.File]::ReadAllText($mark) -eq $now) { return }
    [void](Invoke-Page @{ log = $tail -join "`n" })
    [IO.File]::WriteAllText($mark, $now)
  } catch { Say "Couldn't send the log to the web page: $($_.Exception.GetBaseException().Message)" }
}

function Ask([string]$Question, [string]$Current) {
  $answer = "$(Read-Host $(if ($Current) { "$Question (Enter = $Current)" } else { $Question }))".Trim()
  if ($answer) { $answer } else { $Current }
}

function Ask-Secret([string]$Question, [string]$Current) {
  $s = Read-Host "$Question (hidden$(if ($Current) { ', Enter = keep' }))" -AsSecureString
  if ($s.Length) { (New-Object Management.Automation.PSCredential 'x', $s).GetNetworkCredential().Password } else { $Current }
}

function Start-Setup {
  $saved = Read-Settings
  if (-not $Frame) { $script:Frame = Ask 'Network address of the frame, for example 192.168.1.50' $saved.Frame }
  if ($Frame -notmatch '^(?:https?://)?([^/:\s]+)(?::(\d+))?') { throw "That isn't a network address." }
  $script:Frame = $Matches[1] + ':' + $(if ($Matches[2] -and $Matches[2] -notin '80', '8080') { $Matches[2] } else { '8443' })
  [FrameSync]::Learn = $true
  try { [void](Invoke-Frame OPTIONS '' -Ok 200, 204, 401, 404) } catch { if ("$_" -notlike '*rejected*') { throw } } finally { [FrameSync]::Learn = $false }
  [FrameSync]::Pin = [FrameSync]::Seen
  $user = Ask 'Slideshow user name' $(if ($saved.User) { $saved.User } else { 'admin' })
  $script:Settings = [pscustomobject]@{ Album = "$($saved.Album)"; Frame = $Frame; User = $user; Password = (Ask-Secret 'Slideshow password' $saved.Password); Pin = [FrameSync]::Pin; Page = ''; Key = '' }
  [void](Get-FrameFiles)   # stops here if the login is wrong
  $page = Ask 'Address of the web page for adding albums, ending in /exec (- = none)' $saved.Page
  if ($page -and $page -ne '-') {
    if ($page -notmatch $PageLink) { throw "That isn't the web page's address." }
    $Settings.Page = $page; $Settings.Key = Ask 'Key from the Laptop tab of its sheet' $saved.Key
    Say "Albums added on the web page: $(@((Invoke-Page).albums).Count)"
  } elseif (-not $Album) { $script:Album = Ask 'Share link of the Google Photos album to show' $saved.Album }
  # With a page, one saved from before is kept as it is, so that a page set up later gets it on its list.
  if ($Album) {
    if ($Album -notmatch "^$AlbumLink$") { throw "That isn't a Google Photos share link." }
    Say "Album: $(Get-Count @(Read-Album $Album))"
    $Settings.Album = $Album
  } elseif (-not $Settings.Page) { throw 'Without the web page, a share link is needed.' }
  Save-Secret $SettingsFile $Settings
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
  if ($Setup -or -not (Test-Path $SettingsFile)) { Start-Setup }

  Remove-Task
  Get-ChildItem $updateDir, $logDir -File | Where-Object Name -notin 'arrived.txt', 'google.bin' | Remove-Item   # start again from this copy, with a full sync, but keep what is new and the Google sign-in
  $target = Join-Path $InstallDir 'frame-sync.ps1'; $logFile = Join-Path $logDir 'frame-sync.log'
  if ($PSCommandPath -ne $target) { Copy-Item $PSCommandPath $target -Force }
  $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$target`" -Folder `"$Folder`" -UpdateUrl `"$UpdateUrl`" -Log `"$logFile`""
  $task = @{
    Action    = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument $arguments
    Trigger   = New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)   # does nothing while it is running
    Principal = New-ScheduledTaskPrincipal -UserId 'S-1-5-19' -LogonType ServiceAccount
    Settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Hours 1)
  }
  [void](Register-ScheduledTask $TaskName @task -Description 'Copies new album photos and videos to the photo frame.' -Force)
  Say 'Installed. First background run:'
  Start-ScheduledTask $TaskName; $until = (Get-Date).AddMinutes(3)
  do { Start-Sleep 2; $text = @(Get-Content $logFile -Encoding UTF8 -ErrorAction SilentlyContinue) } until (@($text -match '  (Done|ERROR): ').Count -or (Get-Date) -gt $until)
  if ($text) { $text | ForEach-Object { Say "  $_" } } else { throw 'The background run left no log, so it may not have started.' }
}

function Remove-Task {   # and what it has running, which stopping the task may leave behind
  if (Get-ScheduledTask $TaskName -ErrorAction SilentlyContinue) { Stop-ScheduledTask $TaskName; Unregister-ScheduledTask $TaskName -Confirm:$false }
  Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Where-Object { $_.CommandLine -like "*$InstallDir*-Log*" } | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

function Uninstall-Task {
  Remove-Task
  if (Test-Path $InstallDir) { Remove-Item $InstallDir -Recurse -Force }
  Say 'Uninstalled. What is already on the frame stays there.'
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
  if ($SignIn) { Start-SignIn; exit 0 }
  if (-not $Check -and ($Setup -or -not (Test-Path $SettingsFile))) {
    if ($Worker) { throw 'No saved settings. Run -Install -Setup.' }
    Start-Setup
  } elseif ($Settings = Read-Settings) {
    [FrameSync]::Pin = $Settings.Pin
    if (-not $Frame) { $Frame = $Settings.Frame }
  }
  if ($Check -and -not $OnlyAlbum -and -not $Settings) { throw 'Give the album link with -Album.' }
  $code = 0
  if ($Worker) { Send-Log; Watch-Page; exit $code }
  $answer = if ($Settings.Page -and -not $OnlyAlbum) { Read-Page }
  Read-Google; [void](Open-Google)
  if ($Check) { [void]@(Read-Albums (Get-Albums $answer)); exit 0 }
  Sync-Frame (Get-Albums $answer) @(Get-FrameFiles)
} catch { Say "ERROR: $_"; if ($Pause) { [void](Read-Host 'Press Enter to close') }; $code = 2 }
exit $code
# end of frame-sync
