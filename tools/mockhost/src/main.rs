//! `ferrix-mockhost` — run ferrixd plugins without a server.
//!
//! ```text
//! ferrix-mockhost inspect  <plugin.wasm>
//! ferrix-mockhost call     <plugin.wasm> <hook> <payload-json> [--world world.json] [--config key=value]... [--grant cap]...
//! ferrix-mockhost conformance <plugin.wasm>...
//! ```

use std::process::ExitCode;

use anyhow::{Context, Result, bail};
use ferrix_mockhost::{Plugin, World, conformance, inspect, wire_initialize};

const USAGE: &str = "usage:
  ferrix-mockhost inspect <plugin.wasm>
      list imports, hooks and the capabilities the module needs; fails if ferrixd would refuse it
  ferrix-mockhost call <plugin.wasm> <hook> <payload-json> [--world FILE] [--config KEY=VALUE]... [--grant CAP]... [--no-load]
      load the plugin (calling ferrix_on_load first unless --no-load), call one hook, print the outcome as JSON
  ferrix-mockhost conformance <plugin.wasm>...
      run the demo-plugin scenario shared by every SDK example
  ferrix-mockhost wire-start <plugin.wasm> [<out.wasm>]
      make the module's `_initialize` export its start function (TinyGo and other
      reactor-style toolchains), rewriting the file in place unless <out.wasm> is given
  ferrix-mockhost --version";

fn main() -> ExitCode {
    let args: Vec<String> = std::env::args().skip(1).collect();
    match run(&args) {
        Ok(code) => code,
        Err(err) => {
            eprintln!("error: {err:#}");
            ExitCode::from(2)
        }
    }
}

fn read(path: &str) -> Result<Vec<u8>> {
    std::fs::read(path).with_context(|| format!("reading {path}"))
}

fn plugin_name(path: &str) -> String {
    std::path::Path::new(path)
        .file_stem()
        .map_or_else(|| "plugin".into(), |s| s.to_string_lossy().into_owned())
}

fn run(args: &[String]) -> Result<ExitCode> {
    match args.first().map(String::as_str) {
        Some("--version" | "-V" | "version") => {
            println!(
                "ferrix-mockhost {} (plugin ABI {})",
                env!("CARGO_PKG_VERSION"),
                ferrix_mockhost::ABI_VERSION
            );
            Ok(ExitCode::SUCCESS)
        }
        Some("inspect") => {
            let [_, path] = args else { bail!("{USAGE}") };
            let info = inspect(&read(path)?)?;
            println!("{}", serde_json::to_string_pretty(&info)?);
            let mut problems = Vec::new();
            if !info.foreign_imports.is_empty() {
                problems.push(format!(
                    "imports outside the ferrix ABI: {}",
                    info.foreign_imports.join(", ")
                ));
            }
            if !info.has_memory {
                problems.push("no `memory` export".to_owned());
            }
            if info.needs_start_wiring {
                problems.push(
                    "`_initialize` is never called by ferrixd (run `ferrix-mockhost wire-start`)"
                        .to_owned(),
                );
            }
            if !info.has_alloc {
                problems.push("no `alloc` export".to_owned());
            }
            if problems.is_empty() {
                Ok(ExitCode::SUCCESS)
            } else {
                eprintln!("ferrixd would refuse this module: {}", problems.join("; "));
                Ok(ExitCode::FAILURE)
            }
        }
        Some("call") => {
            let [_, path, hook, payload, rest @ ..] = args else {
                bail!("{USAGE}")
            };
            let mut world = World::default();
            let mut grants: Vec<String> = Vec::new();
            let mut load = true;
            let mut it = rest.iter();
            while let Some(flag) = it.next() {
                match flag.as_str() {
                    "--world" => {
                        let file = it.next().context("--world needs a file")?;
                        let text = std::fs::read_to_string(file)
                            .with_context(|| format!("reading {file}"))?;
                        let config = std::mem::take(&mut world.config);
                        world = serde_json::from_str(&text).context("parsing the world file")?;
                        world.config.extend(config);
                    }
                    "--config" => {
                        let kv = it.next().context("--config needs KEY=VALUE")?;
                        let (k, v) = kv.split_once('=').context("--config needs KEY=VALUE")?;
                        world.config.insert(k.to_owned(), v.to_owned());
                    }
                    "--grant" => {
                        grants.push(it.next().context("--grant needs a capability")?.clone())
                    }
                    "--no-load" => load = false,
                    other => bail!("unknown flag {other}\n{USAGE}"),
                }
            }
            if !grants.is_empty() {
                world.grants = Some(grants);
            }
            let name = plugin_name(path);
            let mut plugin = Plugin::load(&name, &read(path)?, world)?;
            if load && plugin.exports("ferrix_on_load") {
                let out = plugin.call_load(&name);
                for line in &out.logs {
                    eprintln!("[{}] {}", line.level, line.text);
                }
                if let Some(trap) = out.trap {
                    eprintln!("ferrix_on_load trapped: {trap}");
                }
            }
            if !plugin.exports(hook) {
                bail!("the plugin does not export {hook}");
            }
            let out = plugin.call(hook, payload);
            println!("{}", serde_json::to_string_pretty(&out)?);
            Ok(if out.trap.is_some() {
                ExitCode::FAILURE
            } else {
                ExitCode::SUCCESS
            })
        }
        Some("wire-start") if (2..=3).contains(&args.len()) => {
            let input = &args[1];
            let output = args.get(2).unwrap_or(input);
            let wired = wire_initialize(&read(input)?)?;
            std::fs::write(output, wired).with_context(|| format!("writing {output}"))?;
            println!("{output}: `_initialize` is now the start function");
            Ok(ExitCode::SUCCESS)
        }
        Some("conformance") if args.len() > 1 => {
            let mut failed = false;
            for path in &args[1..] {
                match conformance::run(&read(path)?) {
                    Ok((checks, fuel)) => {
                        println!("PASS {path} ({checks} checks, max fuel {fuel})")
                    }
                    Err(failures) => {
                        failed = true;
                        println!("FAIL {path}");
                        for f in failures {
                            println!("  - {f}");
                        }
                    }
                }
            }
            Ok(if failed {
                ExitCode::FAILURE
            } else {
                ExitCode::SUCCESS
            })
        }
        _ => {
            eprintln!("{USAGE}");
            Ok(ExitCode::from(2))
        }
    }
}
