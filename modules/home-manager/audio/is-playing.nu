#!/usr/bin/env nu

def main [] {
  if (
    (
      rmpc status
      | from json
      | get state
    ) != Play
  ) and (playerctl status != Playing) {
    exit 1
  }
}
