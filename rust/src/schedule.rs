//! Scheduled rotation: a new IP every so many minutes while it is switched on.
//! The setting lives in one small file, shared by the backend of every monitor.

use std::fs::{self, File, OpenOptions};
use std::os::unix::fs::OpenOptionsExt;
use std::os::unix::io::AsRawFd;

use crate::config::Ctx;
use crate::util::write_file_atomic;

pub const MIN_MINUTES: i64 = 1;
pub const MAX_MINUTES: i64 = 60;
const DEFAULT_MINUTES: i64 = 30;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Repeat {
    Off,
    /// One rotation, and then it switches itself off.
    Once,
    /// Until the user switches it off.
    Always,
}

impl Repeat {
    pub fn parse(name: &str) -> Option<Repeat> {
        match name {
            "off" => Some(Repeat::Off),
            "once" => Some(Repeat::Once),
            "on" => Some(Repeat::Always),
            _ => None,
        }
    }

    pub fn name(self) -> &'static str {
        match self {
            Repeat::Off => "off",
            Repeat::Once => "once",
            Repeat::Always => "on",
        }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Schedule {
    pub repeat: Repeat,
    pub minutes: i64,
    /// When it was last switched on or changed; the wait counts from there.
    pub since: i64,
}

impl Default for Schedule {
    fn default() -> Self {
        Schedule { repeat: Repeat::Off, minutes: DEFAULT_MINUTES, since: 0 }
    }
}

impl Schedule {
    fn parse(text: &str) -> Option<Schedule> {
        let mut parts = text.split_whitespace();
        let repeat = Repeat::parse(parts.next()?)?;
        let minutes = parts.next()?.parse::<i64>().ok()?;
        let since = parts.next()?.parse::<i64>().ok()?;
        if !(MIN_MINUTES..=MAX_MINUTES).contains(&minutes) || since < 0 {
            return None;
        }
        Some(Schedule { repeat, minutes, since })
    }

    /// When the next rotation is due: one interval after the latest of `marks`
    /// (past rotations, failed or not, whoever asked for them). Marks from the
    /// future, left by a clock that went back, are ignored.
    pub fn next_at(&self, marks: &[i64], now: i64) -> i64 {
        let base = marks
            .iter()
            .chain([&self.since])
            .copied()
            .filter(|t| *t <= now)
            .max()
            .unwrap_or(0);
        base + self.minutes * 60
    }
}

/// The saved setting; off when there is none or it cannot be read.
pub fn load(ctx: &Ctx) -> Schedule {
    fs::read_to_string(&ctx.cfg.schedule_file)
        .ok()
        .and_then(|text| Schedule::parse(&text))
        .unwrap_or_default()
}

/// Saves a change. Switching it on or changing the time starts the wait over, so
/// a shorter time never rotates at once; going from one repetition to the other
/// keeps counting.
pub fn save(ctx: &Ctx, repeat: Repeat, minutes: i64, now: i64) -> std::io::Result<()> {
    let minutes = minutes.clamp(MIN_MINUTES, MAX_MINUTES);
    let current = load(ctx);
    let counting = current.repeat != Repeat::Off && repeat != Repeat::Off;
    let since = if counting && current.minutes == minutes { current.since } else { now };
    write(ctx, Schedule { repeat, minutes, since })
}

/// Switches off a single rotation that has just been done, unless the setting
/// was changed in the meantime.
pub fn finish(ctx: &Ctx, done: Schedule) -> std::io::Result<()> {
    if done.repeat != Repeat::Once || load(ctx) != done {
        return Ok(());
    }
    write(ctx, Schedule { repeat: Repeat::Off, ..done })
}

fn write(ctx: &Ctx, s: Schedule) -> std::io::Result<()> {
    let line = format!("{}\t{}\t{}\n", s.repeat.name(), s.minutes, s.since);
    write_file_atomic(&ctx.cfg.schedule_file, line.as_bytes(), 0o600)
}

/// The bar runs one backend per monitor and only one may rotate: the first to
/// take this lock, which is freed when its process ends.
#[derive(Default)]
pub struct Turn(Option<File>);

impl Turn {
    pub fn take(&mut self, ctx: &Ctx) -> bool {
        if self.0.is_some() {
            return true;
        }
        let path = ctx.cfg.lockfile.with_extension("schedule");
        let Ok(file) = OpenOptions::new().write(true).create(true).mode(0o600).open(path) else {
            return false;
        };
        if unsafe { libc::flock(file.as_raw_fd(), libc::LOCK_EX | libc::LOCK_NB) } != 0 {
            return false;
        }
        self.0 = Some(file);
        true
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_ctx(name: &str) -> (Ctx, std::path::PathBuf) {
        let base = std::env::temp_dir().join(format!("iprotate-{}-{}", name, std::process::id()));
        let _ = fs::remove_dir_all(&base);
        fs::create_dir_all(&base).unwrap();
        let mut cfg = crate::config::Config::from_args(&["--daemon".to_string()]).unwrap();
        cfg.schedule_file = base.join("auto-rotate");
        cfg.lockfile = base.join("test.lock");
        (Ctx::new(cfg), base)
    }

    #[test]
    fn is_off_until_asked_and_ignores_damaged_files() {
        let (ctx, base) = test_ctx("schedule-load");
        assert_eq!(load(&ctx).repeat, Repeat::Off);
        for bad in ["", "on", "on x 5", "on 0 5", "on 61 5", "on -3 5", "maybe 5 5", "on 5 -1"] {
            fs::write(&ctx.cfg.schedule_file, bad).unwrap();
            assert_eq!(load(&ctx), Schedule::default(), "{:?}", bad);
        }
        fs::remove_dir_all(base).unwrap();
    }

    #[test]
    fn stays_between_a_minute_and_an_hour() {
        let (ctx, base) = test_ctx("schedule-limits");
        for (asked, kept) in [(-5, 1), (0, 1), (1, 1), (17, 17), (60, 60), (61, 60), (i64::MAX, 60)] {
            save(&ctx, Repeat::Always, asked, 1000).unwrap();
            assert_eq!(load(&ctx).minutes, kept);
        }
        fs::remove_dir_all(base).unwrap();
    }

    #[test]
    fn a_change_starts_the_wait_over_and_repeating_it_does_not() {
        let (ctx, base) = test_ctx("schedule-since");
        save(&ctx, Repeat::Always, 10, 1000).unwrap();
        save(&ctx, Repeat::Always, 10, 1500).unwrap();
        assert_eq!(load(&ctx).since, 1000);
        save(&ctx, Repeat::Always, 5, 2000).unwrap();
        assert_eq!(load(&ctx), Schedule { repeat: Repeat::Always, minutes: 5, since: 2000 });
        // The last rotation is older than the interval, yet nothing is due.
        assert_eq!(load(&ctx).next_at(&[100], 2000), 2300);
        fs::remove_dir_all(base).unwrap();
    }

    #[test]
    fn changing_the_repetition_keeps_counting() {
        let (ctx, base) = test_ctx("schedule-repeat");
        save(&ctx, Repeat::Once, 10, 1000).unwrap();
        save(&ctx, Repeat::Always, 10, 1300).unwrap();
        assert_eq!(load(&ctx), Schedule { repeat: Repeat::Always, minutes: 10, since: 1000 });
        save(&ctx, Repeat::Off, 10, 1400).unwrap();
        save(&ctx, Repeat::Once, 10, 9000).unwrap();
        assert_eq!(load(&ctx), Schedule { repeat: Repeat::Once, minutes: 10, since: 9000 });
        fs::remove_dir_all(base).unwrap();
    }

    #[test]
    fn a_single_rotation_switches_itself_off() {
        let (ctx, base) = test_ctx("schedule-once");
        save(&ctx, Repeat::Once, 10, 1000).unwrap();
        finish(&ctx, load(&ctx)).unwrap();
        assert_eq!((load(&ctx).repeat, load(&ctx).minutes), (Repeat::Off, 10));
        // Changed while it was rotating: the new choice stays.
        save(&ctx, Repeat::Once, 10, 2000).unwrap();
        let done = load(&ctx);
        save(&ctx, Repeat::Always, 10, 2001).unwrap();
        finish(&ctx, done).unwrap();
        assert_eq!(load(&ctx).repeat, Repeat::Always);
        // Repeating is never switched off by a rotation.
        finish(&ctx, load(&ctx)).unwrap();
        assert_eq!(load(&ctx).repeat, Repeat::Always);
        fs::remove_dir_all(base).unwrap();
    }

    #[test]
    fn counts_from_the_last_rotation() {
        let s = Schedule { repeat: Repeat::Always, minutes: 10, since: 1000 };
        assert_eq!(s.next_at(&[0, 0], 1200), 1600);
        assert_eq!(s.next_at(&[1300, 1250], 1400), 1900);
        // Asleep for hours: due since long ago, once.
        assert!(s.next_at(&[1300], 90_000) < 90_000);
        assert_eq!(s.next_at(&[1300, 90_005], 90_005), 90_605);
        // The clock went back: a mark from the future does not hold it up.
        assert_eq!(s.next_at(&[9_999_999], 1400), 1600);
    }

    #[test]
    fn only_one_backend_takes_the_turn() {
        let (ctx, base) = test_ctx("schedule-turn");
        let (mut first, mut second) = (Turn::default(), Turn::default());
        assert!(first.take(&ctx));
        assert!(!second.take(&ctx));
        assert!(first.take(&ctx));
        drop(first);
        assert!(second.take(&ctx));
        fs::remove_dir_all(base).unwrap();
    }
}
