# photo-frame

Copies new photos from a shared Google Photos album to a photo frame, with a
caption on each one: who added it, when it was taken, and the nearest town.
People add photos to the album; the frame shows them.

## What you need

- A frame running the [Slideshow](https://slideshow.digital/) app. Change its
  default password first.
- A Windows 10 or 11 PC on the same network as the frame. Photos arrive while
  it is on and awake.
- A Google Photos album with link sharing turned on.

## Install

Download `frame-sync.ps1` on the PC, open Slideshow on the frame, and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\frame-sync.ps1" -Install
```

It asks for an administrator's OK, the album link, the frame's address and its
Slideshow login, and offers to download a list of towns for the captions. After
that it checks for new photos every 30 minutes, whoever is signed in. You can
delete the downloaded file afterwards.

| To | Run the same command with |
|---|---|
| change the album, address or login | `-Install -Setup` |
| remove everything from the PC | `-Uninstall` |

## Updates

Installed copies fetch `frame-sync.ps1` from the `main` branch here before each
run, so **a push to `main` runs on every PC that has it installed**. A version
that is incomplete or has syntax errors is ignored, and one that crashes is
replaced by the version before it.

The installed copy itself only fetches and starts updates. Changes to
`-Install`, or to how updates work, need a new `-Install` on the PC.

## Good to know

- Nothing is ever deleted, in the album or on the frame.
- The album link, address and login are stored encrypted on the PC, in a folder
  only administrators can open. They are never sent here.
- The task runs under Windows' restricted Local Service account.
- Anyone with the album link can see the album, and the exact location of its
  photos if location sharing is on.
- Reading the album through its share link is unofficial. If Google changes the
  page, new photos stop arriving until the script is updated.
- Only the first page of a very long album is read. The log says so when that
  happens. The log is `C:\Program Files\frame-sync\log\frame-sync.log`.

Town names come from [GeoNames](https://www.geonames.org/), CC BY 4.0.
