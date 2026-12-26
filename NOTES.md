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

## Open

- Tested only against stand-ins, not Google or the frame: albums longer than one
  page, videos, removal, the switches on the album page, and the PC putting its
  setup album on the page's list.
- On Google, the album page opens and takes the PC's log, so the key works. Adding
  an album there hasn't been tried.
- An older installed copy updating itself, and the fallback from a version that
  crashes, last passed on a draft from before the web page and removal were
  added. They weren't re-run on what was pushed.

## Rejected

- Google's Photos APIs: since March 2025 they show an app only what it uploaded
  itself, or what someone picks by hand each time.
- A Google login on the album page, to list people's own albums there: the APIs
  above can't list them, so it would only show who added what.
- Google's Ambient API, made for photo frames, where people choose the albums in
  Google Photos itself: Google first has to accept the project as a partner, then
  review it twice. Its get-started and media-items guides don't mention shared
  albums or videos.
- OpenPhotoFrame: it needs Android 7.0 or newer.
- A shared Nextcloud folder: it needs a Nextcloud server.
- A private GitHub repo for the album list and the log: people without GitHub
  couldn't add albums, and its token would expire.
- A Google Form for adding albums: it can't show what is already on the list, and
  the log would need a second one.
- Telegram or email for adding albums: everyone would need the same app, or the
  script a mailbox to read.
