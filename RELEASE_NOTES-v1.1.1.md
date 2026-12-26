# Ohbee Preview 1.1.1

This update improves browsing reliability, strengthens image decoding limits,
and makes Finder actions safer when files change on disk.

## What changed

- Rapid navigation cancels obsolete image, GIF, and thumbnail work. An animated
  frame stays tied to the image it belongs to.
- Reopening a folder refreshes thumbnails. Selecting an image with hard links
  preserves the exact path you opened.
- Move to Trash checks the displayed file version immediately before the
  operation and reports an error if the file has been replaced.
- Large-folder discovery uses less peak memory, and arrow-key navigation in
  the thumbnail sidebar avoids scanning the file list.
- Ohbee checks the file's actual image format, dimensions, and estimated decoded
  size before asking ImageIO to decode it.

## Installation

Download `Ohbee-Preview-1.1.1-macOS.zip`, extract it, and move
**Ohbee Preview.app** into Applications. The archive contains the Apple Silicon
build for macOS 14 or later. This build uses ad-hoc signing for local use.

ImageIO security fixes ship with macOS. Install the latest security update
available for your Mac before opening images from untrusted sources.
[Apple security releases](https://support.apple.com/en-us/100100)
