# Ohbee Preview 1.1.2

This update fixes problems introduced in 1.1.1 that could block valid images,
Move to Trash, and Reveal in Finder.

## What changed

- One image that is slow to read, such as a file on a disconnected network
  drive, no longer keeps the next image waiting. Two stalled files at the same
  time can still delay a third.
- Move to Trash works after you add a Finder tag or make another metadata-only
  change. It still stops if the file has been edited or replaced.
- Reveal in Finder works after you edit and save the displayed image in another
  app.
- Large 16-bit grayscale and RGB images in TIFF or PNG format open when their
  decoded size fits the 512 MiB limit. Version 1.1.1 overestimated the size of
  some of these images and rejected them.
- HEIC image sequences with the `.heic` extension open again and show their
  first image.

## Installation

Download `Ohbee-Preview-1.1.2-macOS.zip`, extract it, and move
**Ohbee Preview.app** into Applications. The archive contains the Apple Silicon
build for macOS 14 or later. This build uses ad-hoc signing and is not notarized
by Apple.

ImageIO security fixes ship with macOS. Install the latest security update
available for your Mac before opening images from untrusted sources.
[Apple security releases](https://support.apple.com/en-us/100100)
