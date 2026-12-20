# Sending a document to Google Docs

File > Send to Google Docs... uploads the current document to your Google Drive as a Word file, and Drive converts it to a native
Google Docs document. Sending it again updates the same Google Docs document (the link stays the same). The local file stays the
original: nothing comes back from Google Docs.

## One-time setup: your own client id and secret

mkwrite has no Google credentials of its own, so you make a free "desktop app" client in your own Google account. It takes about
ten minutes, once.

1. Go to <https://console.cloud.google.com/> and create a project (any name).
2. APIs & Services > Library: find **Google Drive API** and turn it on.
3. APIs & Services > OAuth consent screen: choose **External**, give it a name and your e-mail address, and add yourself under
   **Test users**. (It can stay in "Testing" mode. Google then asks you to sign in again about once a week.)
4. APIs & Services > Credentials > Create credentials > **OAuth client ID**, application type **Desktop app**.
5. Copy the client id and the client secret into File > Google Docs Settings... in mkwrite.

The first time you send a document, your browser opens on a Google page where you sign in and allow mkwrite. Google sends the browser
back to a small web server that mkwrite runs on your computer only (127.0.0.1) for that one answer.

## What it can do, and what it keeps

- mkwrite asks only for the `drive.file` permission: it can see and change the files **it made itself**, and nothing else in your
  Drive.
- The client id, the secret, the sign-in (a refresh token) and the list of local files that were sent (to update the same Google
  document next time) are kept in `google.json` in the settings folder (`~/.config/mkwrite/` on Linux, `%LOCALAPPDATA%\mkwrite\` on
  Windows), readable by you only. Google Docs Settings... > Sign out removes the sign-in.
- Web requests are made by the `curl` program (part of Windows 10 and 11; a package named curl on Linux). Secrets go to it in a
  temporary file, not on the command line.
- New documents go into a folder named **mkwrite** in the top level of your Drive, which mkwrite makes itself on the first send
  (and finds again, or makes again, if it is deleted). You can move a document to another folder in Google Drive: later sends
  still update it, wherever it is.
- If you delete the document in Google Docs, the next send makes a new one.

## Notes

- The conversion is done by Google from the .docx that mkwrite writes, so it keeps what Word files keep: styles become direct
  formatting, footnotes, headers and footers and simple columns are kept, helper marks (such as the MKBible provenance) are lost.
- Updating an existing Google document with a new file is done through the Drive API's upload-and-convert; if Google ever refuses
  it, the message is shown.
