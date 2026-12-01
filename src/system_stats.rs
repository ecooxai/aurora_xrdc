use std::{collections::HashMap, time::Instant};
use sysinfo::{Networks, Pid, ProcessRefreshKind, ProcessesToUpdate, System};

pub struct StatsSampler {
    system: System,
    networks: Networks,
    server_pid: Pid,
    launcher_pid: Option<Pid>,
    last_at: Instant,
    last_tx_bytes: u64,
    last_rx_bytes: u64,
}

#[derive(Debug, Clone, Copy)]
pub struct Sample {
    pub cpu_usage: f32,
    pub aurora_cpu_usage: Option<f32>,
    pub memory_used_mb: u64,
    pub memory_total_mb: u64,
    pub aurora_memory_mb: Option<u64>,
    pub swap_used_mb: u64,
    pub swap_total_mb: u64,
    pub net_tx_kbps: f32,
    pub net_rx_kbps: f32,
}

impl StatsSampler {
    pub fn new() -> Self {
        let mut system = System::new();
        system.refresh_cpu_usage();
        refresh_processes(&mut system);
        let launcher_pid = std::env::var("VIBE_RDESK_LAUNCHER_PID")
            .ok()
            .and_then(|value| value.parse::<u32>().ok())
            .map(Pid::from_u32);
        let mut networks = Networks::new_with_refreshed_list();
        networks.refresh(true);
        let last_tx_bytes = networks.values().map(|net| net.total_transmitted()).sum();
        let last_rx_bytes = networks.values().map(|net| net.total_received()).sum();
        Self {
            system,
            networks,
            server_pid: Pid::from_u32(std::process::id()),
            launcher_pid,
            last_at: Instant::now(),
            last_tx_bytes,
            last_rx_bytes,
        }
    }

    pub fn sample(&mut self) -> Sample {
        self.system.refresh_cpu_usage();
        self.system.refresh_memory();
        refresh_processes(&mut self.system);
        self.networks.refresh(true);
        let now = Instant::now();
        let seconds = now.duration_since(self.last_at).as_secs_f32().max(0.001);
        let tx_bytes_now: u64 = self
            .networks
            .values()
            .map(|net| net.total_transmitted())
            .sum();
        let rx_bytes_now: u64 = self.networks.values().map(|net| net.total_received()).sum();
        let tx_delta = tx_bytes_now.saturating_sub(self.last_tx_bytes);
        let rx_delta = rx_bytes_now.saturating_sub(self.last_rx_bytes);
        self.last_at = now;
        self.last_tx_bytes = tx_bytes_now;
        self.last_rx_bytes = rx_bytes_now;
        let aurora = self.aurora_usage();
        Sample {
            cpu_usage: self.system.global_cpu_usage(),
            aurora_cpu_usage: aurora.map(|(cpu, _)| cpu),
            memory_used_mb: self.system.used_memory() / 1024 / 1024,
            memory_total_mb: self.system.total_memory() / 1024 / 1024,
            aurora_memory_mb: aurora.map(|(_, memory)| memory / 1024 / 1024),
            swap_used_mb: self.system.used_swap() / 1024 / 1024,
            swap_total_mb: self.system.total_swap() / 1024 / 1024,
            net_tx_kbps: (tx_delta as f32 * 8.0) / seconds / 1000.0,
            net_rx_kbps: (rx_delta as f32 * 8.0) / seconds / 1000.0,
        }
    }

    fn aurora_usage(&self) -> Option<(f32, u64)> {
        let processes = self.system.processes();
        let server = processes.get(&self.server_pid)?;
        let root = self.launcher_pid
            .filter(|pid| Some(*pid) == server.parent() && processes.contains_key(pid))
            .unwrap_or(self.server_pid);
        let mut children = HashMap::<_, Vec<_>>::new();
        for process in processes.values() {
            if let Some(parent) = process.parent() {
                children.entry(parent).or_default().push(process);
            }
        }

        let mut pending = vec![processes.get(&root)?];
        let mut cpu = 0.0;
        let mut memory = 0;
        while let Some(process) = pending.pop() {
            cpu += process.cpu_usage();
            memory += process.memory();
            if let Some(descendants) = children.get(&process.pid()) {
                pending.extend(descendants);
            }
        }
        Some((cpu / self.system.cpus().len().max(1) as f32, memory))
    }
}

fn refresh_processes(system: &mut System) {
    system.refresh_processes_specifics(
        ProcessesToUpdate::All,
        true,
        ProcessRefreshKind::nothing().with_cpu().with_memory().without_tasks(),
    );
}
