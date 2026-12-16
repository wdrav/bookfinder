# Book Finder

A small macOS menu bar app for finding and downloading EPUBs. Type a title, pick a result, and the book is saved to your Downloads folder.

## Sources

Book Finder searches all of these at once. Standard Ebooks results are always listed first.

| Source | Notes |
|---|---|
| Standard Ebooks | Professionally formatted |
| Project Gutenberg | Proofread public-domain books |
| Wikisource | Proofread transcriptions |
| Z-Library | Needs a free Z-Library account (see below) |
| Internet Archive | Scanned books, rebuilt into clean EPUBs automatically |
| Open Library | Catalog lookup; borrowable titles open in your browser |

## Requirements

- macOS 13 or later
- Apple's command line tools (Xcode is not needed)

## Install

1. Install the command line tools (skip if you already have them):
   ```
   xcode-select --install
   ```
2. Download this repo (green **Code** button → **Download ZIP**, or `git clone https://github.com/wdrav/bookfinder.git`) and open Terminal in that folder.
3. Build the app:
   ```
   ./build.sh
   ```
4. Move it to Applications and open it:
   ```
   cp -R BookFinder.app /Applications/
   open /Applications/BookFinder.app
   ```

If macOS says the app can't be opened because it's from an unidentified developer, right-click `BookFinder.app` → **Open** → **Open**.

To start it at login, add Book Finder in System Settings → General → Login Items.

## Use

1. Click the book icon in the menu bar. The Book Finder window opens, or comes to the front if it's already open.
2. Type a title and press Return.
3. Click **Download** next to a result. The EPUB is saved to your Downloads folder, and the button changes to **Show** to reveal it in Finder.
4. Results with an **Open** button (some Open Library entries) can't be downloaded directly. They open the book's page in your browser.

## Z-Library login

On first launch Book Finder asks for your Z-Library email and password. You can click **Skip** and use the other sources without it.

- The current site is available on [1lib.sk](1lib.sk)
- Change it later with **Z-Library Login…** at the bottom of the window. Saved details are filled in for you.
- Credentials are stored in `~/Library/Application Support/BookFinder/.env`, readable only by you.
- You can also set `ZLIB_EMAIL` and `ZLIB_PASSWORD` as environment variables, or put them in a `.env` file next to the app.
- Z-Library limits each account to a number of downloads per day (10 on a free account).
- Z-Library searches run through a hidden web view, so you need an internet connection that can reach Z-Library in a normal browser.

## Updating

Pull the latest code and rebuild:

```
git pull
./build.sh
cp -R BookFinder.app /Applications/
```

If you downloaded the ZIP instead, download it again and repeat the install steps.

## Troubleshooting

- **No results from Z-Library:** check your login with **Z-Library Login…**, and confirm you can open Z-Library in your browser on the same network.
- **"Couldn't download that one":** the message in the window gives the reason, such as a daily limit or a source with no EPUB.
- **Menu bar icon missing:** the menu bar may be full. Open `BookFinder.app` again to bring the window back.

## Notes

Only download books you have the right to access. Standard Ebooks, Project Gutenberg and Wikisource are public domain. Check the rules for your country before using other sources.

## License

Released under the [MIT License](LICENSE).
