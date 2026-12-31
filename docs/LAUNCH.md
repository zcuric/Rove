# Rove beta launch

Lead with the moment someone changes folders halfway through a task. They want to preview a note without losing their place, or copy a song to a drive without juggling windows. Let them do one of those things in the [browser demo](https://zcuric.github.io/Rove/#demo) before asking them to install software.

## What to post

The clips use generated files. The full film includes narration and music. The comparison and workflow clips work muted. Keep the matching captions with the full film. The following drafts stand alone.

### Launch day

> I’m building Rove, a file manager for Mac. Search a folder, preview with Space, then close it and press Escape. The same file is still selected.
>
> Try it with sample files in your browser. The Mac beta is free to download.
>
> https://zcuric.github.io/Rove/

Attach the explainer. The visual description is “A blue folder opens to show a stack of documents. Finder and Rove open the same folder. A chart shows repeat timings, then a short demo previews a note and returns to the original file.”

### Follow-up with the measurements

> I opened a folder of 50,000 generated files 20 more times on one Mac. Median time to visible rows was 298.29 ms in Finder and 15.48 ms in Rove with the inspector on. Warm cache, build 30.
>
> First opens and slower results are here.
> https://zcuric.github.io/Rove/?build=30#speed

Attach the side-by-side opening clip. The visual description is “Two separately recorded filename columns open at the same command. Rove displays names first on the repeat. A chart shows both medians on the same zero-based scale.”

Keep the link to the raw data. The inspector can read ahead before the keypress. The timings describe one workload on one Mac. The recording is one example. Its frames do not determine the 20-run medians.

### Workflow follow-up

> Here’s a little detail in Rove. Search the folder, press ↓, then Space. Read a note, close it and press Escape. Your original selection is back.
>
> What’s the first thing you’d miss if you switched from Finder?
>
> https://zcuric.github.io/Rove/#demo

Attach the workflow clip. The visual description is “Rove filters a folder of sample files on Vis, shows a rendered Markdown note, returns to Chart of Vis, then opens a second pane and a photo.”

### Tab split

> Drag a tab onto another in Rove. Move left, right, up or down to see where the folder will open. Let go to put them together. Separate Tabs brings both back.
>
> Try it with sample folders at https://zcuric.github.io/Rove/#demo

Attach [the silent walkthrough](../site/media/tab-split.mp4). It uses the actual preview states from build 41’s test window with generated photos and an illustrated pointer. The timing is illustrative. Visual description — A pointer drags Photos onto Shortlist in Rove. The preview moves right, above, left and below. The two folders open side by side.

## First week

1. **Before publishing**, test a fresh browser session, play the captioned movie, verify the ZIP checksum and run the distribution checks on the extracted app. Keep the release marked as a prerelease. Record the current download counts against the tag.
2. **Day one**, use the sample-folder link in the launch post. Pin a short reply explaining that Finder can stay the default, that Apple notarized build 42 and that setup is reversible. Do not ask people to weaken system protections.
3. **Day two**, share the measurement clip and method. Invite independent runs on other Macs. For a useful report, ask for the macOS version, chip, drive type, folder size, build and whether the inspector was enabled.
4. **Day four**, share the short workflow clip and invite one concrete example of a failed task. For file-transfer reports, ask whether the source and destination were on the same volume. Ask for generated filenames and reproducible steps. Keep paths and personal screenshots out of public issues.
5. **Day seven**, group reports by task. Prioritize data loss, failed copies, inaccessible controls and startup problems. Publish one short before-and-after clip when a reported issue is fixed. Keep requests for customizations separate from regressions.

## What to count

Use GitHub's aggregate release asset counts and the repository's traffic summary. Compare a 24-hour snapshot with day seven, for the release ZIP. A download can be a retry or a verification request. It does not establish an install or active user. The demo has no analytics beacon.

```sh
gh api repos/zcuric/Rove/releases/tags/v0.1.0-beta.42 \
  --jq '.assets[] | [.name, .download_count] | @tsv'
gh api repos/zcuric/Rove/traffic/views --jq '[.count, .uniques] | @tsv'
```

Record how many people report completing the workflow, how many report a blocker and what the first blocker was. Make the next release easy to judge against those reports.

## Recording the demos

The [film](https://zcuric.github.io/Rove/#film) has a [caption track](../site/media/rove.vtt) and a transcript. The folder-opening comparison uses build 30, the same version as the [published measurements](../benchmarks/archive/build-30). The workflow demonstration uses build 31. The benchmark numbers come from the full sessions. The film shows separate takes aligned on the keyboard commands. It trims pauses in the workflow.

Record on an idle Mac using disposable copies of the release apps and fresh output directories. Give the recording tools Accessibility, event posting and Screen Recording access only as needed. The tools check focus and fixture identity. A failed check ends the take. Never publish raw diagnostics or a desktop capture.

- [Record a comparison](../script/record_lookup.swift) on the generated 50,000-file fixture. Use a fresh directory for the [generator](../benchmarks/fixtures.swift) so Finder starts at the top. Only the name column is exported. Keep the timestamps and hold each displayed frame until the next timestamp.
- [Record the tour](../script/record_workflow.swift) with `--split` to include search, formatted Markdown, selection restoration and a generated photo. Check the entire take for unrelated windows, personal names, account names and paths.
- [Prepare frames](../script/film/prepare.py) from the manifests using ffmpeg and ffprobe. The [renderer](../script/film/render.cjs) uses local art, Chrome, Node and `puppeteer-core`. The narrated film also needs a private 44-second stereo mix. Review the rendered film with and without captions. The unedited recordings and production audio stay outside the published site.
- Run `python3 -B script/site_timings.py --check` and `node script/verify_site.cjs` before publishing. The browser check needs Chrome, `puppeteer-core` and `axe-core`. Use `--public` to run the same checks against the live Pages site. Screenshots stay in `.build/SiteChecks/`.
