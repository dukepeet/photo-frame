# photo-frame

Copies new photos and videos from shared Google Photos albums to a photo frame.
Photos get a caption: who added it, when it was taken, and the nearest town.
People add to the albums; the frame shows them. What is taken out of an album
goes from the frame too.

## What you need

- A frame running the [Slideshow](https://slideshow.digital/) app. Change its
  default password first.
- A Windows 10 or 11 PC on the same network as the frame. Photos arrive while
  it is on and awake.
- A Google Photos album with link sharing turned on.
- Optional: a web page where anyone can add an album or switch one off (below).

## Install

Download `frame-sync.ps1` on the PC, open Slideshow on the frame, and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\frame-sync.ps1" -Install
```

It asks for an administrator's OK, the album link, the frame's address and its
Slideshow login, and offers to download a list of towns for the captions. After
that it checks for new photos every 30 minutes, whoever is signed in, and with the
web page below it notices changes on the page within a minute or so. You can delete
the downloaded file afterwards.

| To | Run the same command with |
|---|---|
| change the album, address, login or web page | `-Install -Setup` |
| remove everything from the PC | `-Uninstall` |

## A page for adding albums

People open a link, paste an album's share link and press a button. Below that,
every album on the list has a switch: off takes its photos from the frame, on
brings them back. A button checks the albums for new photos without waiting for the
next half hour. They need no account and nothing installed. The page is in
Hungarian, runs free on Google Apps Script, and keeps its list in a Google Sheet
of yours.

1. Make an empty [Google Sheet](https://sheets.new), open **Extensions > Apps
   Script**, replace what is there with [`album-page.gs`](album-page.gs) and save.
2. **Deploy > New deployment**, type **Web app**, execute as yourself, access for
   **Anyone** (not "Anyone with Google account"). Allow the access it asks for.
3. Open the address you get, ending in `/exec`, once. The sheet now has three tabs.
4. On the PC, run `-Install -Setup` and give it the address and the key from the
   **Laptop** tab.
5. Send the address, without the key, to whoever may add albums.

The PC asks the page for the list every minute and syncs when something in it is
new: an album added, switched or deleted, the button, or an album's checksum. The
page works the checksums out from what is in each album, every half hour while the PC
is asking. The PC also syncs once a day regardless, and tries again after 30 minutes
if a sync didn't fully work. While the page can't be reached, nothing is added to the
frame or removed from it.

The album given at setup goes on the list once, as **Fő album**, with a switch like
the rest; a different one given with `-Setup` joins it.

In the sheet, **Albumok** is the list: `ki` under **Be/ki** means off, and deleting a
row takes the album off the page as well. **Megnézve** says when the page last read
the album, or why it couldn't. An album without a checksum still works: the PC then
looks for new photos itself, every 30 minutes. **Napló** is the PC's log, updated
when something changes and at least once a day while the PC is on.

When `album-page.gs` changes here, the page doesn't follow by itself: paste the new
one over the old and save. Pick `list` at the top and press **Run**, in case it needs
a new permission, then **Deploy > Manage deployments > Edit > New version**. The
address, the key and the list stay.

## Updates

Installed copies fetch `frame-sync.ps1` from the `main` branch here every half hour
or so, so **a push to `main` runs on every PC that has it installed**. A version
that is incomplete or has syntax errors is ignored, and one that crashes is
replaced by the version before it.

The installed copy itself only fetches and starts updates. Changes to
`-Install`, or to how updates work, need a new `-Install` on the PC.

## Good to know

- The albums are never changed. On the frame, only files this script put there are
  removed, and only when every album could be read in full. So an album that is
  emptied, or whose link is turned off, stays on the frame until it is switched off
  or taken off the list.
- Videos are fetched as 720p MP4, or 360p if there is no 720p, up to 300 MB
  each; bigger ones are skipped. They have no caption, and Slideshow plays them in full.
- The settings, with the login and the page's key, are stored encrypted on the PC,
  in a folder only administrators can open. They are never sent to this repo.
- The task runs under Windows' restricted Local Service account.
- Anyone with the page's address can put photos on the frame, switch any album on
  or off, start a sync, and sees the names of the albums, but not their links.
- Anyone with the album link can see the album, and the exact location of its
  photos if location sharing is on.
- Reading albums through their share links is unofficial. If Google changes the
  page, new items stop arriving until the script is updated.
- The log on the PC is `C:\Program Files\frame-sync\log\frame-sync.log`.

Town names come from [GeoNames](https://www.geonames.org/), CC BY 4.0.

Notes for working on it are in [NOTES.md](NOTES.md).
