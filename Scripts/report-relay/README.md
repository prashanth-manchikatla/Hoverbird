# The Report relay

Ask Hoverbird's **Report** button (shown when Hoverbird can't do something you asked) sends that one
request, and Hoverbird's and macOS's versions, to this small Google Apps Script web app. The script
mails them to the Google account that deployed it, so no email address is written in the app, the
build or this repository. See [docs/privacy.md](../../docs/privacy.md) for what is sent and when.

A build only offers Report when it's given the web app's URL at build time. Without one, Report is
hidden and requests Hoverbird couldn't do stay in the log on the Mac.

## Deploy it (once)

1. Open [script.google.com](https://script.google.com) with the Google account that should receive
   the reports, and click **New project**. Name it, for example "Hoverbird Report".
2. Replace the editor's contents with [`Code.gs`](Code.gs) and save.
3. Click **Deploy › New deployment**, choose the type **Web app**, and set:
   - **Execute as:** Me
   - **Who has access:** Anyone
4. Click **Deploy** and allow the permissions Google asks for (sending email as you). Copy the
   **Web app URL**: it looks like `https://script.google.com/macros/s/<long id>/exec`.

## Give the URL to builds (never commit it)

- Local builds: save the URL, on one line, in a file named `report-endpoint` in your signing folder
  (the folder `HB_SIGNING_DIR` points to, which is outside the repository), or pass it as
  `HB_REPORT_ENDPOINT=<url>` to `./Scripts/build.sh`.
- Release builds: add it as the repository secret `HB_REPORT_ENDPOINT`; the release workflow passes
  it to the build.
- An update Hoverbird builds itself keeps the URL of the copy that builds it.

`build.sh` accepts only that URL shape, and says "Report: on" or "Report: off" while it builds.

## Limits

The script accepts only Hoverbird's report format, cuts each field to a fixed length, sends plain
text, and mails at most 40 reports a day (change `DAILY_LIMIT` in `Code.gs`). To stop reports, open
**Deploy › Manage deployments** and archive the deployment.
