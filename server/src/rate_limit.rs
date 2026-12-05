use std::collections::HashMap;
use std::sync::Mutex;
use std::time::{Duration, Instant};

/// In-memory failed-attempt limiter for login and recovery.
pub struct RateLimiter {
    inner: Mutex<HashMap<String, Vec<Instant>>>,
    window: Duration,
    max: usize,
}

impl RateLimiter {
    pub fn new(max: usize, window: Duration) -> Self {
        Self {
            inner: Mutex::new(HashMap::new()),
            window,
            max,
        }
    }

    pub fn login() -> Self {
        Self::new(5, Duration::from_secs(15 * 60))
    }

    fn prune(times: &mut Vec<Instant>, window: Duration) {
        let cutoff = Instant::now() - window;
        times.retain(|t| *t > cutoff);
    }

    pub fn check(&self, key: &str) -> bool {
        let mut map = self.inner.lock().expect("rate mutex");
        let times = map.entry(key.to_string()).or_default();
        Self::prune(times, self.window);
        times.len() < self.max
    }

    pub fn fail(&self, key: &str) {
        let mut map = self.inner.lock().expect("rate mutex");
        let times = map.entry(key.to_string()).or_default();
        Self::prune(times, self.window);
        times.push(Instant::now());
    }

    pub fn clear(&self, key: &str) {
        self.inner.lock().expect("rate mutex").remove(key);
    }
}
