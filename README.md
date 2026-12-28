# IconSwipe

<img src="layout/Library/IconSwipe/icon.png" width="128" alt="IconSwipe icon">

Swipe up, down, left or right on a Home Screen app icon to run RemoteCompanion actions.
A swipe set for one app replaces the Any App swipe in that direction.

Rootless (Dopamine), iOS 15+. Needs RemoteCompanion 4.5.0 or newer.

Build: `make package FINALPACKAGE=1`
(A12 and newer need an arm64e slice, built on a Mac: add `ARCHS="arm64 arm64e"`.)

Inspired by Ryan Petrich
