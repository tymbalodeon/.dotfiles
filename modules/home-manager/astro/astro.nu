def cache-file [] {
  let base = try {
    $env.XDG_CACHE_HOME
  } catch {
    $env.HOME
    | path join ".cache"
  }

  $base
  | path join "astro/astro.json"
}

def icon [phase: string] {
  let icon = {
    "New Moon": 🌕
    "Waxing Crescent": 🌖
    "First Quarter": 🌗
    "Waxing Gibbous": 🌘
    "Full Moon": 🌑
    "Waning Gibbous": 🌒
    "Last Quarter": 🌓
    "Waning Crescent": 🌔
  } | get $phase

  $"($icon)\u{fe0e}"
}

# FIXME: types
def event-time [event: any] {
  $event
  | format date "%I:%M %p"
}

def days-until [days: float type: string] {
  let days = ($days | into int)

  let pluralized = if $days > 1 {
    "days"
  } else {
    "day"
  }

  let icon = {
    Full: (icon "Full Moon")
    New: (icon "New Moon")
  } | get $type

  $"($icon) in ($days) ($pluralized)"
}

# TODO: use a shared function
def waybar-json [text: string tooltip: string = ""] {
  {
   text: ($text | str trim)
   tooltip: ($tooltip | str trim)
  }
  | to json
  | jq --compact-output --unbuffered
}

def get-data [at: datetime] {
  let base = "https://www.cyclecalcs.com/v2"
  let lat = (location latitude)
  let lon = (location longitude)
  let at = ($at | format date %Y-%m-%d)

  http get $"($base)/today?&at=($at)&lat=($lat)&lon=($lon)&tz=US/Eastern&include=sun,moon,events,night"
}

def get-new-moon-data [
  seasons: table<name: string, datetime: string>
] {
  let now = (date now)

  let solstices = (
    $seasons
    | where name =~ December
    | get datetime
    | each {
      |solstice|

      let datetime = ($solstice | into datetime)

      {
        datetime: $datetime
        is-past: ($datetime < $now)
      }
    }
  )

  let most_recent_solstice_date = (
    $solstices
    | where is-past
    | last
    | get datetime
  )

  let next_solstice_date = (
    $solstices
    | where {not $in.is-past}
    | first
    | get datetime
  )

  mut new_moon = $most_recent_solstice_date
  mut new_moons = []

  while $new_moon < $next_solstice_date {
    let at_param = (
      $new_moon + 2day
      | format date "%Y-%m-%d"
    )

    $new_moon = (
      http get $"https://www.cyclecalcs.com/v2/moon?at=($at_param)"
      | get data.next_phases
      | where code == new_moon
      | first
      | get instant
      | into datetime
      | date to-timezone local
    )

    if ($new_moon < $next_solstice_date) {
      $new_moons = ($new_moons | append $new_moon)
    }
  }

  $new_moons
}

def get-season-data [] {
  http get https://www.cyclecalcs.com/v2/seasons
  | get data.seasons
  | select name_neutral start
  | rename name datetime
}

# Get current astro-(nomical/logical) data
def astro [
  --force # Ignore cache and fetch new data
] {
  let cache_file = (cache-file)

  # TODO: force a refresh if the current location doesn't match the cached one?!
  if $force or not ($cache_file | path exists) or (
    try {
      (date now) - (
        open $cache_file
        | get timestamp
        | into datetime
      # TODO: link time to waybar module dynamically
      ) > 6hr
    } catch { true }
  ) {
    try {
      mut attempts = 0

      while (
        nmcli connection show --active
        | from ssv
        | where TYPE == wifi
        | is-empty
      ) {
        if $attempts > 5 {
          return
        }

        sleep 1sec

        $attempts += 1
      }

      let current_date = (date now)
      let today = (get-data ($current_date))
      let tomorrow = (get-data ($current_date + 1day))
      let seasons = (get-season-data)

      let data = {
        new-moons: (get-new-moon-data $seasons)
        seasons: $seasons
        timestamp: $current_date
        today: $today.data
        tomorrow: $tomorrow.data
      }

      $data
      | save --force (cache-file)

      pkill -RTMIN+4 waybar

      $data
    } catch {
      {}
    }
  } else {
    if ($cache_file | path type) == file {
      open $cache_file
    } else {
      {}
    }
  }
}

def "astro moon" [] {
  help astro moon
}

# Get info about the current moon phase
def "astro moon phase" [
  --format # Display formatted version of the data
] {
  let astro = (astro)

  if ($astro | is-empty) {
    return
  }

  let moon_phase = ($astro | get today.moon.phase)
  let name = $moon_phase.name
  let icon = (icon $name)

  if $format {
    $"($icon) ($name) \((
      $moon_phase.illumination_percent
      | math round
    ) %\)"
  } else {
    {
      name: $name
      icon: $icon
      illumination: $moon_phase.illumination_percent
    }
  }
}

def is-past [event: datetime] {
  ((date now) - $event | into int) > 0
}

# FIXME: types
def get-rise-set-time [data: any type: string] {
  try {
    $data
    | get $type
    | first
    | into datetime
  }
}

# FIXME: types
def get-future-event [type: string today: any tomorrow: any] {
  let today = (get-rise-set-time $today $type)
  let tomorrow = (get-rise-set-time $tomorrow $type)

  if ($today | is-empty) {
    $tomorrow
  } else if ($tomorrow | is-empty) {
    $today
  } else if (is-past $today) {
    $tomorrow
  } else {
    $today
  }
}

def get-rise-set [type: string format: bool] {
  let astro = (astro)

  if ($astro | is-empty) {
    return
  }

  let today = ($astro | get today | get $type | get rise_set)
  let tomorrow = ($astro | get tomorrow | get $type | get rise_set)
  let rise = (get-future-event rise $today $tomorrow)
  let set = (get-future-event set $today $tomorrow)

  if $format {
    let rise_set = [
      {name: rise timestamp: $rise}
      {name: set timestamp: $set}
    ]
    | sort-by timestamp

    let icon = match $type {
      "moon" => ""
      "sun" => ""
    }

    $rise_set
    | each {
        |item|

        if $item.name == rise {
          $"($icon)↑ (event-time $item.timestamp)"
        } else {
          $"($icon)↓ (event-time $item.timestamp)"
        }
    }
    | to text --no-newline
  } else {
    {
      rise: $rise
      set: $set
    }
  }
}

# Get times for the next Moonrise and Moonset
def "astro moon rise-set" [
  --format # Display formatted version of the data
] {
  get-rise-set "moon" $format
}

def days-from-now [event: datetime] {
  $"(($event - (date now)) | format duration day)s"
}

# Get times for the next New and Full Moons
def "astro moon next" [
  --format # Display formatted version of the data
] {
  let astro = (astro)

  if ($astro | is-empty) {
    return
  }

  let today_new = ($astro | get today.moon.next_new_moon | into datetime)
  let today_full = ($astro | get today.moon.next_full_moon | into datetime)
  let tomorrow_new = ($astro | get tomorrow.moon.next_new_moon | into datetime)

  let tomorrow_full = (
    $astro
    | get tomorrow.moon.next_full_moon
    | into datetime
  )

  let now = (date now)

  let new = if $today_new < $now {
    $tomorrow_new + 1day
  } else {
    $today_new
  }

  let full = if $today_full < $now {
    $tomorrow_full + 1day
  } else {
    $today_full
  }

  if $format {
    let next = [
      {name: new timestamp: $new}
      {name: full timestamp: $full}
    ]
    | sort-by timestamp

    $next
    | each {
        |item|

        if $item.name == full {
          $"(icon "Full Moon") (days-from-now $item.timestamp)"
        } else {
          $"(icon "New Moon") ((days-from-now $item.timestamp))"
        }
    }
    | to text --no-newline
  } else {
    {
      new: $new
      full: $full
    }
  }
}

def "astro moon waybar" [] {
  let text = (astro moon phase --format)

  let tooltip = (
    [
      (astro moon rise-set --format)
      (astro moon next --format)
    ]
    | to text --no-newline
  )

  let text = if ($text | is-empty) {
    ""
  } else {
    $text
  }

  let tooltip = if ($tooltip | is-empty) {
    ""
  } else {
    $tooltip
  }

  waybar-json $text $tooltip
}

def astrological-signs [] {
  {
    1: {sign: ♑︎ name: Capricorn}
    2: {sign: ♒︎ name: Aquarius}
    3: {sign: ♓︎ name: Pisces}
    4: {sign: ♈︎ name: Aries}
    5: {sign: ♉︎ name: Taurus}
    6: {sign: ♊︎ name: Gemini}
    7: {sign: ♋︎ name: Cancer}
    8: {sign: ♌︎ name: Leo}
    9: {sign: ♍︎ name: Virgo}
    10: {sign: ♎︎ name: Libra}
    11: {sign: ♏︎ name: Scorpio}
    12: {sign: ♐︎ name: Sagittarius}
  }
}

def get-lunar-months [] {
  let signs = (astrological-signs)

  {
    1: {name: "The Devil" numeral: "XV"}
    2: {name: "The Star" numeral: "XVII"}
    3: {name: "The Moon" numeral: "XVIII"}
    4: {name: "The Emperor" numeral: "IV"}
    5: {name: "The Hierophant" numeral: "V"}
    6: {name: "The Lovers" numeral: "VI"}
    7: {name: "The Chariot" numeral: "VII"}
    8: {name: "Strength" numeral: "VIII"}
    9: {name: "The Hermit" numeral: "IX"}
    10: {name: "Justice" numeral: "XI"}
    11: {name: "Death" numeral: "XIII"}
    12: {name: "Temperance" numeral: "XIV"}
    13: {name: "The Fool" numeral: "0"}
  }
  | values
  | enumerate
  | each {
      |month| 

      let index = $month.index

      let sign = if $month.index == 12 {
        ""
      } else {
        $signs
        | values
        | get (($index + 1) mod 12)
        | get sign
      }

      $month.item
      | insert sign $sign
    }
}

def "astro lunar-month" [] {
  let astro = (astro)

  if ($astro | is-empty) {
    return
  }

  let now = (date now)

  $astro
  | get new-moons
  | each {into datetime}
  | where {$now > $in}
  | length
}

def "astro lunar-month info" [month?: int] {
  let month = (
    if ($month | is-empty) {
      astro lunar-month
    } else {
      $month
    }
    | into string
  )

  start (
    get-lunar-months
    | get $month
    | get name
    | str replace --all " " "_"
    | append "_(tarot_card)"
    | prepend https://en.wikipedia.org/wiki/
    | str join
  )
}

def "astro lunar-month waybar" [] {
  let lunar_month = (astro lunar-month)

  if ($lunar_month | is-empty) {
    return
  }

  let month = (
    get-lunar-months
    | get ($lunar_month - 1)
  )

  let ordinal = match $lunar_month {
    1 => "st"
    2 => "nd"
    3 => "rd"
    _ => "th"
  }

  (
    waybar-json
      $"($month.numeral): ($month.name) ($month.sign)"
      $"($lunar_month)($ordinal) lunar month"
  )
}

def "astro sun" [] {
  help astro sun
}

# Get current data about the sun
def "astro sun rise-set" [
  --format # Display formatted version of the data
] {
  get-rise-set "sun" $format
}

def "astro sun waybar" [] {
  let rise_set = (astro sun rise-set --format | lines)

  if ($rise_set | is-empty) {
    return
  }

  waybar-json ($rise_set | first) ($rise_set | last)
}

# Get the current sun sign
def "astro sign" [] {
  let date = (date now)
  let month = ($date | format date %m | into int)
  let day = ($date | format date %d | into int)

  match $month {
    1 => (if $day <= 19 { "♑︎" } else { "♒︎" })
    2 => (if $day <= 18 { "♒︎" } else { "♓︎" })
    3 => (if $day <= 20 { "♓︎" } else { "♈︎" })
    4 => (if $day <= 19 { "♈︎" } else { "♉︎" })
    5 => (if $day <= 20 { "♉︎" } else { "♊︎" })
    6 => (if $day <= 21 { "♊︎" } else { "♋︎" })
    7 => (if $day <= 22 { "♋︎" } else { "♌︎" })
    8 => (if $day <= 22 { "♌︎" } else { "♍︎" })
    9 => (if $day <= 22 { "♍︎" } else { "♎︎" })
    10 => (if $day <= 23 { "♎︎" } else { "♏︎" })
    11 => (if $day <= 21 { "♏︎" } else { "♐︎" })
    12 => (if $day <= 21 { "♐︎" } else { "♑︎" })
  }
}

def "astro sign waybar" [] {
  let sign = (astro sign)

  let name = (
    astrological-signs
    | values
    | where sign == $sign
    | first
    | get name
  )

  waybar-json $sign $name
}
