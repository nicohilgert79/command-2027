// SPDX-License-Identifier: GPL-3.0-or-later
//! Prüfsumme über den Quelltext von Simulation und Protokoll. Nur wer genau denselben hat, rechnet auch
//! dasselbe und darf mitspielen.

use std::path::{Path, PathBuf};
use std::{env, fs};

fn main() {
    let here = PathBuf::from(env::var("CARGO_MANIFEST_DIR").unwrap());
    let mut files = vec![here.join("src/protocol.rs"), here.join("../../Cargo.lock")];
    collect(&here.join("../sim/src"), &mut files);
    files.sort();
    let mut sum = 0xCBF2_9CE4_8422_2325_u64;
    for file in &files {
        println!("cargo:rerun-if-changed={}", file.display());
        // Unter Windows enden Zeilen vielleicht anders.
        for byte in fs::read(file).unwrap().iter().filter(|b| **b != b'\r') {
            sum = (sum ^ u64::from(*byte)).wrapping_mul(0x0100_0000_01B3);
        }
    }
    println!(
        "cargo:rerun-if-changed={}",
        here.join("../sim/src").display()
    );
    println!("cargo:rustc-env=SOURCES={sum}");
}

fn collect(folder: &Path, files: &mut Vec<PathBuf>) {
    for entry in fs::read_dir(folder).unwrap() {
        let path = entry.unwrap().path();
        if path.is_dir() {
            collect(&path, files);
        } else if path.extension().is_some_and(|e| e == "rs") {
            files.push(path);
        }
    }
}
