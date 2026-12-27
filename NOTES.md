# Notes

For whoever works on this next: what the frame needs, what is still untested and
what was ruled out. Setup and behaviour are in the [README](README.md).

## The frame

AgfaPhoto APF1000WIFI, sold as a Frameo frame, 1280x800.

- Android 6.0.1 (API 23), 32-bit ARM (`armeabi-v7a`): any app for it has to
  support both.
- adb needs a USB-A to USB-C cable, with the USB-C end in the frame. Over C-to-C,
  Windows doesn't detect the frame, even with a cable that works for a phone.
- Slideshow plays the content path `album/*`, files randomly, 10 seconds each. A
  plain `*` covers only the top folder and misses the album.
- Slideshow starts at boot, which needs Android's "display over other apps"
  permission.
- After a restart, Slideshow is on screen in about 75 seconds, but Wi-Fi takes
  about three and a half minutes to rejoin, and the clock reads 1970 until then.
  Wait before treating it as a fault.

## Wanted as it is

- Captions name the city district, not just the city.

## Wanted, not built yet

- Albums without link sharing, still in Google Photos.
- Nothing that needs someone at the PC, or as little as possible: code arrives as an
  update, and what a person has to enter is entered somewhere else.

## Open

- Private albums can be read, tested by hand against Google on 2026-12-27 with one
  photo and one video, but nothing is built. The plan: people share an album with a
  Google account made for the frame, link sharing off, and the PC reads it signed in
  as that account. The call it already uses for long albums (`snAcKc`) then needs no
  link key, and `Z5xsfc` lists the albums shared with the account. The sign-in is made
  on any PC and reaches this one through the album page, encrypted for it. The page
  can't read these albums, so the PC looks for new photos itself, every 30 minutes.
- That sign-in is two sets of cookies from one Firefox private window: what
  `photos.google.com` gets, and the `OSID` of `photos.fife.usercontent.google.com`,
  where private pictures are. Each server gets only its own `OSID`. Without the second,
  every download ends at a sign-in page. With both, photos come as `=w1920-h1920` and
  as `=d`, which keeps the location. Videos come only as `=dv`: `=m22` and `=m18` are
  refused with 403. Google's `RotateCookies` call renews the sign-in, which also held
  when left alone for 59 minutes.
- Still to find out about private albums: how long the sign-in lasts, whether it works
  from another network than it was made on, and whether the frame plays the `=dv`
  videos, likely bigger than 720p ones. A throwaway script, `private-album-test.ps1`,
  tests the first by hand; the owner has it, it isn't in the repo. If the sign-in
  doesn't last, next is a signed-in Chrome that the script drives, but that has to run
  as a Windows user, not Local Service.
- Playing one album at a time, tested only against stand-ins. On the frame, check
  that `showFile` replaces what is on screen at once, that nothing from the mix
  shows between two pictures or after a video, and that the page picks up a new
  list when it reloads itself.
- A video's length comes from Google's data, as Google-Photos-Toolkit reads it. Not
  checked against a real album.
- Tested only against stand-ins, not Google or the frame: albums longer than one
  page, videos, removal, the switches, the main album's button, the links on the
  list and the filled-in album name on the album page, and the PC putting its setup
  album on the page's list.
- On Google, the album page opens and takes the PC's log, so the key works. Adding
  an album there hasn't been tried.
- Whether Google shows the page a shared album the way it shows it to a PC. The
  **Megnézve** column answers it: a time means yes, `Nem sikerült` means no. If no,
  the PC reads the albums every 30 minutes and only the list and the button are quick.
- Tested only against stand-ins too: the checksums, the minute check, and the pause
  after a sync that didn't fully work. Not run at all: the changes to `-Install` and
  `-Uninstall` that go with them.
- An older installed copy updating itself, and the fallback from a version that
  crashes, last passed on a draft from before the web page and removal were
  added. They weren't re-run on what was pushed.

## Rejected

- Mixing single pictures, with the new ones more often: without the rest of its
  album, nobody knows what a picture shows.
- Google's own highlights: they are made for each person's account, and the page
  behind an album's share link doesn't mark the best pictures.
- Slideshow's own playlists for whole albums: a playlist takes one file from each
  of its contents in turn, not all of one and then the next.
- Naming the files so that they play in the order wanted: every restart begins with
  the same album until the PC renames them.
- The PC telling the frame what to show next: nothing would play with the PC off.
- The page showing the pictures and videos itself: Slideshow plays them already,
  and the browser on Android 6 may not manage the videos.
- Google's Photos APIs: since March 2025 they show an app only what it uploaded
  itself, or what someone picks by hand each time.
- A Google login on the album page, to list people's own albums there: the APIs
  above can't list them, so it would only show who added what.
- Google's Ambient API, made for photo frames, where people choose the albums in
  Google Photos itself: Google first has to accept the project as a partner, then
  review it twice. Its get-started and media-items guides don't mention shared
  albums or videos.
- For private albums, a sign-in copied out of Chrome or Edge: it is tied to the PC it
  was made on, so only that browser can refresh it.
- For private albums, the owner's own Google account: if Google objects to a script
  using it, that is the account that gets locked.
- For private albums, the phone app's protocol: its known client, gpmc, needs Python,
  and it is one more undocumented protocol to keep up with.
- A second script in the repo for the PC to run: the installed copy fetches only
  `frame-sync.ps1`, and what it starts has no window to ask anything in.
- OpenPhotoFrame: it needs Android 7.0 or newer.
- A shared Nextcloud folder: it needs a Nextcloud server.
- A private GitHub repo for the album list and the log: people without GitHub
  couldn't add albums, and its token would expire.
- A Google Form for adding albums: it can't show what is already on the list, and
  the log would need a second one.
- Telegram or email for adding albums: everyone would need the same app, or the
  script a mailbox to read.
- Opening the home network so the PC can be told to sync from outside: too much
  exposure for a photo frame, when the PC can ask the page every minute instead.
- A CSV file in Drive for the checksums: the page would need access to all of Drive,
  and it would be a second copy of the list. Publishing the sheet as CSV wouldn't keep
  them fresh: the page works them out when the PC asks it for the list.
- Comparing the date of the latest photo instead of a checksum: an old photo added
  today doesn't move it, and neither do most deletions.
- A timed trigger in Apps Script for the checksums: it needs one more permission and
  runs while the PC is off, when nobody reads them.
- Waiting before a removal, or reading the album twice, in case Google sends half a
  list: it has never been seen, and the next sync would bring the photos back.
