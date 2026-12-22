///|
fn digits(s : String, start : Int32, size : Int32) -> Int32? {
  let mut value = 0

  for i in start..<(start + size) {
    let c = s[i]
    guard c >= '0' && c <= '9' else { return None }
    value = value * 10 + c.to_int() - 48
  }

  Some(value)
}

///|
fn offset_seconds(s : String, at : Int32) -> Int32? {
  let remaining = s.length() - at
  if remaining == 1 && s[at] == 'Z' {
    return Some(0)
  }

  guard (
      remaining == 3 || remaining == 5 || (remaining == 6 && s[at + 3] == ':')
    ) &&
    (s[at] == '+' || s[at] == '-') &&
    digits(s, at + 1, 2) is Some(hour) &&
    hour < 24 else {
    return None
  }

  let minutes = if remaining == 3 {
    Some(0)
  } else {
    digits(s, s.length() - 2, 2)
  }

  guard minutes is Some(minute) && minute < 60 else { return None }
  let sign = if s[at] == '+' { 1 } else { -1 }
  Some(sign * (hour * 3600 + minute * 60))
}

///|
pub fn timestamp_seconds(s : String) -> Double? {
  guard s.length() >= 20 &&
    s[4] == '-' &&
    s[7] == '-' &&
    (s[10] == 'T' || s[10] == ' ' || s[10] == 't') &&
    s[13] == ':' &&
    s[16] == ':' &&
    digits(s, 0, 4) is Some(year) &&
    year > 0 &&
    digits(s, 5, 2) is Some(month) &&
    month > 0 &&
    month <= 12 &&
    digits(s, 8, 2) is Some(day) &&
    day > 0 &&
    digits(s, 11, 2) is Some(hour) &&
    hour < 24 &&
    digits(s, 14, 2) is Some(minute) &&
    minute < 60 &&
    digits(s, 17, 2) is Some(second) &&
    second < 60 else {
    return None
  }
  let leap = year % 4 == 0 && (year % 100 != 0 || year % 400 == 0)
  let feb = if leap { 29 } else { 28 }
  let lengths = [31, feb, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
  guard day <= lengths[month - 1] else { return None }
  let prior = year - 1
  // 719162 Gregorian days precede the Unix epoch.
  let mut days = prior * 365 +
    prior / 4 -
    prior / 100 +
    prior / 400 -
    719162 +
    day -
    1

  for i in 0..<(month - 1) {
    days += lengths[i]
  }

  let mut at = 19
  let mut fraction = 0.0

  if s[at] == '.' || s[at] == ',' {
    at += 1
    while at < s.length() && s[at] >= '0' && s[at] <= '9' {
      at += 1
    }
    let width = (at - 20).min(6)
    guard width > 0 && digits(s, 20, width) is Some(part) else { return None }
    let mut scale = 1.0
    for _ in 0..<width {
      scale *= 10
    }
    fraction = part.to_double() / scale
  }

  guard offset_seconds(s, at) is Some(offset) else { return None }
  Some(
    days.to_double() * 86400 +
    (hour * 3600 + minute * 60 + second - offset).to_double() +
    fraction,
  )
}
