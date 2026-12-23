# Third-party notices

## 7-Zip

Ez易压 uses the 7-Zip command-line engine for archive parsing, extraction and
creation.

- Version: 26.05
- Project: https://www.7-zip.org/
- Source: https://github.com/ip7z/7zip/tree/26.05
- Copyright (C) 1999-2026 Igor Pavlov
- License: GNU LGPL, with the unRAR license restriction for the RAR decoder.
  See `Vendor/Licenses/7-Zip-License.txt` for the complete license text.

The bundled executable is built from the unmodified upstream source with
`scripts/build-7zip.sh`. It is signed as part of the Ez易压 app bundle. The
corresponding license text and readme are included in the app at
`Contents/Resources/Licenses/`.

## Apple frameworks and SF Symbols

Ez易压 uses AppKit, FinderSync, QuickLookUI and SF Symbols through system
frameworks. No Apple framework or symbol artwork is redistributed separately.

## App icon

The Ez易压 app icon is provided by the project and packaged by
`scripts/make-icon.py` from `Resources/AppIcon-Source.png`.
