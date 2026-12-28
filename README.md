# photo-frame

Copies new photos and videos from shared Google Photos albums to a photo frame.
Photos get a caption: who added it, when it was taken, and the nearest town.
People add to the albums; the frame shows them. What is taken out of an album
goes from the frame too. Albums can be shared by link, or only with the people you
choose and the frame.

## What you need

- A frame running the [Slideshow](https://slideshow.digital/) app. Change its
  default password first.
- A Windows 10 or 11 PC on the same network as the frame. Photos arrive while
  it is on and awake.
- A Google Photos album with link sharing turned on, or a Google account made for the
  frame, to share albums with (below).
- A web page where anyone can add an album or switch one off (below). Set it up
  before installing. Without it, the frame shows one album, by its share link.

## Install

Download `frame-sync.ps1` on the PC, open Slideshow on the frame, and run:

```powershell
powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\frame-sync.ps1" -Install
```

It asks for an administrator's OK, the frame's address and its Slideshow login, and
the web page's address and key (`-` for no page, and then an album's link). It offers
to download a list of towns for the captions. After that it checks for new photos every
30 minutes, whoever is signed in, and with the web page below it notices changes on the
page within a minute or so. You can delete the downloaded file afterwards.

| To | Run the same command with |
|---|---|
| change the address, login, web page or album link | `-Install -Setup` |
| sign the frame's Google account in, from any PC | `-SignIn` |
| remove everything from the PC | `-Uninstall` |

## Playing one album at a time

Without this, Slideshow mixes the pictures of all albums. With it, the frame plays
one album from its first picture to its last, then picks another, and shows the
album's name in a corner.

- The next album is picked by chance, the newer ones more often. One that has
  played comes back only after half of the others.
- After a restart it begins with a new pick, not where it left off.
- The main album, the one with `igen` under **Fő** in the sheet or the only one without
  the page, plays by months: each month counts as an album.
- New means new to the albums, not recently taken. A picture added today makes its
  album, or its month of the main album, the newest.
- About every fourth or fifth turn goes to highlights, **Friss válogatás**: up to
  twenty pictures taken in the last 90 days, in date order, with the album each is
  from. Each is from a different moment, and both the moments and the pictures are
  picked by chance, so it is different every time. The more pictures were taken of a
  moment, the likelier it is in. A moment ends when nobody takes a picture for half
  an hour. With fewer than eight, there are no highlights. Videos over 30 seconds
  stay out.

The PC puts a page called `album-player.html` on the frame, with the list of what
to play, and updates it when an album changes. The page looks for a new list every
five minutes or so. The frame does the picking, so it works with the PC off too.

To turn it on, in Slideshow's web interface:

1. **Settings > Device settings**: turn on **Allow local API for web pages**, then
   reload Slideshow. This lets the page tell Slideshow what to show. It lets any
   other web page shown there do the same, so show only ones you trust.
2. **Content**: add a **Single file**, `album-player.html`.
3. **Playlists**: set the length of that content to 3600 seconds.
4. **Screen layout**: add a small zone in the top left corner, for example 60% wide
   and 5% high. Put it last in the list, so it is on top, and give it that playlist.

Leave the main zone and its playlist for `album/*` as they are: that is what plays
if the page ever stops. To go back to the mix, delete the small zone.

With **Clear web cache on start** turned off, the frame also remembers over a
restart what it has played, so it never begins with the same album twice running.

## Albums without a share link

Anyone who has an album's share link can open it. To keep an album to the people you
choose, turn link sharing off and share it with a Google account made for the frame,
the way you would with a person. Nobody has to accept anything: the album is on the
page's list and on the frame within half an hour or so.

This needs the page for adding albums (next section). Then, once:

1. Make a new Google account for the frame. Don't use your own: Google may lock an
   account that a script uses.
2. Share an album with it that has a photo in it.
3. On any Windows PC with Firefox, not only the frame's, download `frame-sync.ps1` and run

   ```powershell
   powershell -ExecutionPolicy Bypass -File "$HOME\Downloads\frame-sync.ps1" -SignIn
   ```

   It asks for the page's address and the key from its sheet, and says what to do in
   Firefox. The sign-in goes to the frame's PC through the page, locked so that only
   that PC can open it. Chrome and Edge won't do: their sign-ins only work in the
   browser itself.

After that the page shows the account's address, for people to share their albums with.
An album that is no longer shared with it goes from the list and the frame. If Google
ends the sign-in, what is on the frame stays, the page says that a new one is needed,
and step 3 makes it.

To move an album that is on the frame by its link:

1. Share it with the frame's account, and wait until it is on the page's list a second
   time.
2. If it is the main album, write `igen` under **Fő** in its new row in the sheet.
3. Delete its old row, the one with the share link, in the sheet.
4. Turn link sharing off in the album's options in Google Photos.

## A page for adding albums

People open a link and add photos in one of two ways: a button opens the main album,
the one marked in the sheet, for adding single photos there, or they add an album of
their own. If the frame has a Google account, a button copies its address and opens the
person's albums in Google Photos, to share one with it. The page also takes a share
link. With a link, it fills in the album's name from Google Photos, which they can
change. Below that is the list of albums. A name there opens the album, so people can
add photos to each other's; one without a share link only opens for the people it is
shared with. A switch next to it takes the album's photos from the frame or brings
them back. Another button checks the albums for new photos without waiting for the
next half hour. The page is in Hungarian, runs free on Google Apps Script, and keeps
its list in a Google Sheet of yours.

The page itself needs no account and nothing installed. Adding single photos to an
album needs a Google account, and works unless its owner has turned **Collaborate** off
in the album's sharing settings. An album that is off can't be opened from the page,
and while the main one is off, or none is marked, its button isn't there. If the main
album has no share link, the button only opens it for the people it is shared with.

1. Make an empty [Google Sheet](https://sheets.new), open **Extensions > Apps
   Script**, replace what is there with [`album-page.gs`](album-page.gs) and save.
2. **Deploy > New deployment**, type **Web app**, execute as yourself, access for
   **Anyone** (not "Anyone with Google account"). Allow the access it asks for.
3. Open the address you get, ending in `/exec`, once. The sheet now has four tabs.
4. On the PC, run `-Install`, or `-Install -Setup` if it is installed already, and give
   it the address and the key from the **Laptop** tab.
5. Add an album, or share one with the frame's account, and write `igen` under **Fő** in
   its row in the sheet to make it the main one.
6. Send the address, without the key, to whoever may add albums.

The PC asks the page for the list every minute and syncs when something in it is new:
an album added, switched or deleted, the button, or an album's checksum. The page
works the checksums out from what is in each album, every half hour while the PC is
asking. It can't open albums without a share link, so with a Google sign-in the PC
looks for new photos and albums itself, every 30 minutes. The PC also syncs once a day
regardless, and tries again after 30 minutes if a sync didn't fully work. While the
page can't be reached, nothing is added to the frame or removed from it.

If the PC had an album's link before it had the page, that album goes on the list once,
as **Fő album**, with a switch like the rest. It is the main one until another has
`igen`.

Anyone with the page's address can use the switches, unless you keep them to some
people (next section).

In the sheet, **Albumok** is the list: `ki` under **Be/ki** means off, and deleting a
row takes the album off the page as well, but one shared with the frame's account
comes back while it is shared. `igen` under **Fő** makes that album the main one.
**Megnézve** says when the page last read the album, or why it couldn't. An album without a checksum still works: the PC then looks
for new photos itself, every 30 minutes. **Napló** is the PC's log, updated when
something changes and at least once a day while the PC is on.

When `album-page.gs` changes here, the page doesn't follow by itself: paste the new
one over the old and save. Pick `list` at the top and press **Run**, in case it needs
a new permission, then **Deploy > Manage deployments > Edit > New version**. The
address, the key and the list stay.

## Switches only for some people

With this, the switches only show for people who sign in with Google and are on a list.
Everyone else still sees the albums and can add their own. The frame's own Google account
is always on the list, and each person on it can add and remove others at the bottom of
the page. The login only tells the page the person's address, and it is asked for again
after 90 days.

1. In the sheet's **Belépés** tab, put the page's address, ending in `/exec`, under
   **Az oldal címe**, and your own Google address under **Ki kapcsolhat**. The others can
   go below it, or be added on the page later.
2. In the [Google Cloud console](https://console.cloud.google.com/auth/overview), make a
   project and press **Get started**. Give a name and your address, and choose
   **External** as the audience.
3. Under **Clients**, create one of type **Web application**. As its **Authorized redirect
   URI**, add the page's address exactly as in the sheet.
4. Copy its client ID and client secret to the **Belépés** tab. The switches are now
   behind the login; clearing the client ID opens them to everyone again.

The project can stay in **Testing**: by Google's
[help](https://support.google.com/cloud/answer/15549945), the limits of that don't apply
to a login that only asks for the address. The login link is below the list of albums.

Taking someone off the list works at once. The people on it see each other's addresses.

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
- Videos are fetched as 720p MP4, or 360p if there is no 720p, up to 300 MB each;
  bigger ones are skipped. From albums without a share link, Google only gives a
  converted version, which can be bigger. They have no caption, and Slideshow plays
  them in full.
- The settings, with the login and the page's key, and the Google sign-in are stored
  encrypted on the PC, in a folder only administrators can open. They are never sent to
  this repo.
- The Google sign-in gives access to the whole account, so use that account for nothing
  else. To end it, sign the session out in the account, under **Security > Your devices**.
- The task runs under Windows' restricted Local Service account.
- Anyone with the page's address can put photos on the frame, switch any album on or
  off unless that needs a login, start a sync, and open every album on the list that
  has a share link, because the page gives those out. The page says so where they are
  added. Of the others it shows the names, but they only open for the people they are
  shared with. It also shows the address of the frame's Google account.
- Anyone with the album link can see the album, and the exact location of its
  photos if location sharing is on.
- Reading albums this way, by link or signed in, is unofficial. If Google changes the
  page, new items stop arriving until the script is updated.
- The log on the PC is `C:\Program Files\frame-sync\log\frame-sync.log`.

Town names come from [GeoNames](https://www.geonames.org/), CC BY 4.0.

Notes for working on it are in [NOTES.md](NOTES.md).
