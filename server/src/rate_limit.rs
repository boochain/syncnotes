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
        if let Some(cutoff) = Instant::now().checked_sub(window) {
            times.retain(|t| *t > cutoff);
        }
    }

    pub fn check(&self, key: &str) -> bool {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        let Some(times) = map.get_mut(key) else {
            return true;
        };
        Self::prune(times, self.window);
        if times.is_empty() {
            map.remove(key);
            return true;
        }
        times.len() < self.max
    }

    pub fn fail(&self, key: &str) {
        let mut map = self.inner.lock().unwrap_or_else(|e| e.into_inner());
        if map.len() >= 10_000 {
            let window = self.window;
            map.retain(|_, v| {
                Self::prune(v, window);
                !v.is_empty()
            });
            if map.len() >= 10_000 {
                map.clear();
            }
        }
        let times = map.entry(key.to_string()).or_default();
        Self::prune(times, self.window);
        times.push(Instant::now());
    }

    pub fn clear(&self, key: &str) {
        self.inner
            .lock()
            .unwrap_or_else(|e| e.into_inner())
            .remove(key);
    }
}
