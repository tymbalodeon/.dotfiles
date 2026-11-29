def config-file [] {
  get-config-file web
}

# Show the default browser
def "web default" [] {
 try {
    open (config-file)
    | get default-browser
  } catch {
    "w3m"
  }
}

def available-browsers [] {
  [
    browsh
    chawan
    w3m
  ]
}

# Set the default browser
def "web default set" [browser: string] {
  let browser = ($browser | str lowercase)

  if ($browser | not-in (available-browsers)) {
    error make {
      msg: $"unrecognized browser: `($browser)`. See `web list browsers` for available browsers."
    }
  }

  create-config-directory

  {default-browser: $browser}
  | save --force (config-file)
}

# Browse the web
def --wrapped web [...args: string] {
  let default_browser = (web default)

  let browser = if "--browser" in $args {
    (
      $args
      | str join " "
      | split row "--browser"
      | last
      | str trim
      | split row " "
      | first
    )
  } else {
    $default_browser
  }

  let args = (
    $args
    | where {$in != "--browser"}
  )

  let args = if $browser != $default_browser {
    $args
    | where {$in != $browser}
  } else {
    $args
  }

  run-external $browser ...$args
}

# List available web browsers
def "web list browsers" [] {
  available-browsers
  | to text --no-newline
}
