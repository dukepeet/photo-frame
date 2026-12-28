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
- Nothing needs someone at the PC, or as little as possible: code arrives as an update,
  and what a person has to enter is entered somewhere else.

## Open

- Albums without a share link worked on the frame's PC on 2026-12-28: `-SignIn` from
  another PC and network, the way of the sign-in through the page, reading two shared
  albums in the background task, and sending a photo with its caption and a video to
  the frame. An album shared with the account was in its list without anyone accepting
  it. Only against stand-ins: an album that is no longer shared, the end of a sign-in,
  and an album marked as the main one.
- The page opens an album without a share link by the address it has in the frame's
  account. It was the same in another member's account, checked on one album.
- How long that sign-in lasts. It held for over 11 hours, 9 of them without a renewal.
  Whether it can be renewed from another network than it was made on is open too;
  reading and downloading over a phone's hotspot worked.
- The picture server's own cookie, the `OSID` of `photos.fife.usercontent.google.com`: the
  renewal doesn't touch it, so it may end sooner or later than the rest. The page then
  asks for a new sign-in as well.
- Whether the frame plays the videos from these albums. Google refuses `=m22` and
  `=m18` there with 403, so they come as `=dv`, which is far bigger: 5.5 MB for 5
  seconds, against 3.8 MB for 24 seconds of one by link. The address behind Google's
  own Download button also gives the video, even without the sign-in, but probably as
  uploaded, which the frame may not play.
- Whether an album read by link and signed in gives its items the same ids. If not,
  turning link sharing off for an album on the frame sends all of it again.
- If the sign-in doesn't last: a signed-in Chrome that the script drives, but that has to
  run as a Windows user, not Local Service.
- The login for the switches, tested only against a stand-in for Google: whether
  Google takes the page's `/exec` address as a redirect URI, whether the page gets the
  `code` it adds, and whether phones keep the login between visits. The page is in a
  frame of another site there, and some browsers clear what such a frame keeps.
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
- People's own albums listed on the page, each with a switch that shares it with the
  frame: the APIs above can't list them, and since March 2025 they can't share an
  album either. The way the frame signs in, each person would hand over their whole
  account. A browser extension could do it, but not in the phone app, and everyone
  would have to install it.
- The switches at a second address that Google opens only for the script's owner
  (**Only myself**): others need them too, and a script that runs as its owner isn't
  told who the other visitors are.
- The page running as the visitor, to know who it is: everyone would need access to
  the sheet.
- A secret address with the switches: whoever it is forwarded to has them.
- Google's Ambient API, made for photo frames, where people choose the albums in
  Google Photos itself: Google first has to accept the project as a partner, then
  review it twice. Its get-started and media-items guides don't mention shared
  albums or videos.
- For albums without a share link, a sign-in copied out of Chrome or Edge: it is tied
  to the PC it was made on, so only that browser can refresh it.
- For albums without a share link, the owner's own Google account: if Google objects
  to a script using it, that is the account that gets locked.
- For albums without a share link, the phone app's protocol: its known client, gpmc,
  needs Python, and it is one more undocumented protocol to keep up with.
- A second script in the repo for the PC to run: the installed copy fetches only
  `frame-sync.ps1`, and what it starts has no window to ask anything in.
- Sending the sign-in through the page as it is: it would stay in the sheet's version
  history, readable for whoever can open the sheet.
- Making the sign-in on the frame's PC, or over remote desktop: someone would have to go
  there each time Google ends it.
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
