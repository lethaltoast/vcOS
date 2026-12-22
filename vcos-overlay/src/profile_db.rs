//! Loads vcOS external data files (`scripts\vcos_data\*.txt`) and maps GTA VI 1.0.2.1
//! 64-bit ped model hashes (MurmurHash3_x64_128, seed 0, low 64 bits) to Kerosene categories,
//! generating rich deterministic Watch Dogs 2 profiles with zero Luau memory overhead.

use std::collections::HashMap;
use std::fs;
use std::path::{Path, PathBuf};

/// Exact GTA VI 1.0.2.1 lowercase ASCII MurmurHash3_x64_128 (seed 0, low 64 bits h1).
pub fn mm3_64(input: &str) -> u64 {
    let lower: Vec<u8> = input.bytes().map(|b| b.to_ascii_lowercase()).collect();
    let len = lower.len();
    let nblocks = len / 16;

    let mut h1: u64 = 0;
    let mut h2: u64 = 0;
    const C1: u64 = 0x87c37b91114253d5;
    const C2: u64 = 0x4cf5ad432745937f;

    for i in 0..nblocks {
        let base = i * 16;
        let mut k1 = u64::from_le_bytes(lower[base..base + 8].try_into().unwrap());
        let mut k2 = u64::from_le_bytes(lower[base + 8..base + 16].try_into().unwrap());

        k1 = k1.wrapping_mul(C1).rotate_left(31).wrapping_mul(C2);
        h1 ^= k1;
        h1 = h1.rotate_left(27).wrapping_add(h2).wrapping_mul(5).wrapping_add(0x52dce729);

        k2 = k2.wrapping_mul(C2).rotate_left(33).wrapping_mul(C1);
        h2 ^= k2;
        h2 = h2.rotate_left(31).wrapping_add(h1).wrapping_mul(5).wrapping_add(0x38495ab5);
    }

    let tail = &lower[nblocks * 16..];
    let mut k1: u64 = 0;
    let mut k2: u64 = 0;
    let rem = len & 15;
    if rem >= 15 { k2 ^= (tail[14] as u64) << 48; }
    if rem >= 14 { k2 ^= (tail[13] as u64) << 40; }
    if rem >= 13 { k2 ^= (tail[12] as u64) << 32; }
    if rem >= 12 { k2 ^= (tail[11] as u64) << 24; }
    if rem >= 11 { k2 ^= (tail[10] as u64) << 16; }
    if rem >= 10 { k2 ^= (tail[9] as u64) << 8; }
    if rem >= 9 {
        k2 ^= tail[8] as u64;
        k2 = k2.wrapping_mul(C2).rotate_left(33).wrapping_mul(C1);
        h2 ^= k2;
    }
    if rem >= 8 { k1 ^= (tail[7] as u64) << 56; }
    if rem >= 7 { k1 ^= (tail[6] as u64) << 48; }
    if rem >= 6 { k1 ^= (tail[5] as u64) << 40; }
    if rem >= 5 { k1 ^= (tail[4] as u64) << 32; }
    if rem >= 4 { k1 ^= (tail[3] as u64) << 24; }
    if rem >= 3 { k1 ^= (tail[2] as u64) << 16; }
    if rem >= 2 { k1 ^= (tail[1] as u64) << 8; }
    if rem >= 1 {
        k1 ^= tail[0] as u64;
        k1 = k1.wrapping_mul(C1).rotate_left(31).wrapping_mul(C2);
        h1 ^= k1;
    }

    h1 ^= len as u64;
    h2 ^= len as u64;
    h1 = h1.wrapping_add(h2);
    h2 = h2.wrapping_add(h1);
    h1 = fmix64(h1);
    h2 = fmix64(h2);
    h1.wrapping_add(h2)
}

fn fmix64(mut k: u64) -> u64 {
    k ^= k >> 33;
    k = k.wrapping_mul(0xff51afd7ed558ccd);
    k ^= k >> 33;
    k = k.wrapping_mul(0xc4ceb9fe1a85ec53);
    k ^= k >> 33;
    k
}

pub struct PedModelEntry {
    pub category: String,
    pub display_name: Option<String>,
    pub excluded: bool, // true ONLY for Animals/* and Mannequins
}

pub struct ProfileDb {
    pub male_names: Vec<String>,
    pub female_names: Vec<String>,
    pub last_names: Vec<String>,
    pub occupations: HashMap<String, Vec<String>>,
    pub updates: HashMap<String, Vec<String>>,
    pub models: HashMap<u64, PedModelEntry>,
}

pub struct GeneratedProfile {
    pub name: String,
    pub fact: String,
    pub job_line: String,
    pub age_income: String,
    pub category: String,
    pub excluded: bool,
}

fn read_plain_lines(path: &Path) -> Vec<String> {
    let Ok(text) = fs::read_to_string(path) else {
        return Vec::new();
    };
    text.lines()
        .map(|l| l.trim())
        .filter(|l| !l.is_empty() && !l.starts_with('#'))
        .map(|l| l.to_string())
        .collect()
}

fn read_categorized(path: &Path) -> HashMap<String, Vec<String>> {
    let mut map: HashMap<String, Vec<String>> = HashMap::new();
    let Ok(text) = fs::read_to_string(path) else {
        return map;
    };
    let mut cur = "Default".to_string();
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        if line.starts_with('[') && line.ends_with(']') && line.len() > 2 {
            cur = line[1..line.len() - 1].trim().to_string();
        } else {
            map.entry(cur.clone()).or_default().push(line.to_string());
        }
    }
    map
}

fn read_ped_models(path: &Path) -> HashMap<u64, PedModelEntry> {
    let mut map = HashMap::new();
    let Ok(text) = fs::read_to_string(path) else {
        return map;
    };
    for raw in text.lines() {
        let line = raw.trim();
        if line.is_empty() || line.starts_with('#') {
            continue;
        }
        let cols: Vec<&str> = line.split('|').collect();
        if cols.len() < 2 {
            continue;
        }
        let cat = cols[0].trim();
        let model = cols[1].trim();
        if model.is_empty() {
            continue;
        }
        let excluded = cat.starts_with("Animals/") || cat.eq_ignore_ascii_case("Mannequins");
        let mut display_name = None;
        if cols.len() >= 4 {
            for part in cols[3].split(';') {
                if let Some(rest) = part.trim().strip_prefix("name=") {
                    display_name = Some(rest.trim().to_string());
                }
            }
        }
        let key = if cols.len() >= 3 && cols[2].trim().starts_with("0x") {
            u64::from_str_radix(cols[2].trim().trim_start_matches("0x"), 16).unwrap_or_else(|_| mm3_64(model))
        } else {
            mm3_64(model)
        };
        map.insert(
            key,
            PedModelEntry {
                category: cat.to_string(),
                display_name,
                excluded,
            },
        );
    }
    map
}

impl ProfileDb {
    pub fn load_default() -> Self {
        let mut candidates: Vec<PathBuf> = Vec::new();
        if let Ok(exe) = std::env::current_exe() {
            if let Some(dir) = exe.parent() {
                candidates.push(dir.join("mods").join("vcOS").join("data"));
                candidates.push(dir.join("mods").join("vcOS").join("payload").join("scripts").join("vcos_data"));
                candidates.push(dir.join("scripts").join("vcos_data"));
            }
        }
        candidates.push(PathBuf::from(r"C:\Users\Ollie\AppData\Local\AmericasLauncher\sources\vodka\target\release\mods\vcOS\data"));
        candidates.push(PathBuf::from(r"C:\Users\Ollie\AppData\Local\AmericasLauncher\sources\vodka\target\release\scripts\vcos_data"));
        candidates.push(PathBuf::from(r"C:\Users\Ollie\.gemini\antigravity\scratch\vcOS\data"));

        let data_dir = candidates
            .into_iter()
            .find(|p| std::fs::File::open(p.join("last_names.txt")).is_ok())
            .unwrap_or_else(|| PathBuf::from("scripts\\vcos_data"));

        Self::load_from_dir(&data_dir)
    }

    pub fn load_from_dir(dir: &Path) -> Self {
        let mut male_names = read_plain_lines(&dir.join("names_male.txt"));
        let mut female_names = read_plain_lines(&dir.join("names_female.txt"));
        let mut last_names = read_plain_lines(&dir.join("last_names.txt"));
        if male_names.is_empty() { male_names.push("Tyler".into()); }
        if female_names.is_empty() { female_names.push("Kayla".into()); }
        if last_names.is_empty() { last_names.push("Miller".into()); }

        Self {
            male_names,
            female_names,
            last_names,
            occupations: read_categorized(&dir.join("occupations.txt")),
            updates: read_categorized(&dir.join("recent_updates.txt")),
            models: read_ped_models(&dir.join("ped_models.txt")),
        }
    }

    pub fn generate(&self, seed: u64, model_hash: u64, is_male: bool) -> GeneratedProfile {
        if let Some(entry) = self.models.get(&model_hash) {
            if entry.excluded {
                return GeneratedProfile {
                    name: String::new(),
                    fact: String::new(),
                    job_line: String::new(),
                    age_income: String::new(),
                    category: entry.category.clone(),
                    excluded: true,
                };
            }
            if entry.category == "Player & Protagonists" || entry.category == "Story Characters" {
                let name = entry.display_name.clone().unwrap_or_else(|| "Story Character".into());
                return GeneratedProfile {
                    name,
                    fact: "PROFILE ENCRYPTED / UNAVAILABLE".into(),
                    job_line: entry.category.clone(),
                    age_income: "Stats: Unavailable".into(),
                    category: entry.category.clone(),
                    excluded: false,
                };
            }
        }

        let cat = self
            .models
            .get(&model_hash)
            .map(|e| e.category.as_str())
            .unwrap_or("Default");

        let first_pool = if is_male { &self.male_names } else { &self.female_names };
        let first = &first_pool[(seed as usize) % first_pool.len()];
        let last = &self.last_names[((seed / 13) as usize) % self.last_names.len()];

        let job_pool = self
            .occupations
            .get(cat)
            .filter(|v| !v.is_empty())
            .or_else(|| self.occupations.get("Default"))
            .filter(|v| !v.is_empty());
        let job = job_pool
            .map(|v| v[((seed / 17) as usize) % v.len()].clone())
            .unwrap_or_else(|| "Local Resident".into());

        let upd_pool = self
            .updates
            .get(cat)
            .filter(|v| !v.is_empty())
            .or_else(|| self.updates.get("Default"))
            .filter(|v| !v.is_empty());
        let fact = upd_pool
            .map(|v| v[((seed / 29) as usize) % v.len()].clone())
            .unwrap_or_else(|| "No recent records".into());

        let age = 19 + (seed % 48);
        let inc = (14 + (seed % 85)) * 1000 + ((seed * 3) % 900);

        GeneratedProfile {
            name: format!("{} {}", first, last),
            fact,
            job_line: job,
            age_income: format!("Age: {}  |  Income: ${}", age, inc),
            category: cat.to_string(),
            excluded: false,
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mm3_64_matches_vise_verified_hashes() {
        assert_eq!(mm3_64("banshee"), 0x4892BE1F9E76DE37);
        assert_eq!(mm3_64("a_m_y_skater_01"), 0x4BEC7AD8E68C98D3);
        assert_eq!(mm3_64("a_c_alligator_01"), 0xE16499EB1B7A6734);
    }

    #[test]
    fn loads_real_user_data_files() {
        let dir = Path::new(r"C:\Users\Ollie\.gemini\antigravity\scratch\vcOS\data");
        if dir.join("last_names.txt").exists() {
            let db = ProfileDb::load_from_dir(dir);
            assert!(db.last_names.len() > 3000);
            assert!(db.female_names.len() > 1000);
            assert!(db.male_names.len() > 800);
            assert!(db.models.len() > 2000);
            let frog = db.generate(42, mm3_64("cra_frog_bullamerican_m_00"), true);
            assert!(frog.excluded);
            assert!(frog.category.starts_with("Animals/"), "expected Animals category, got {}", frog.category);

            let mannequin = db.generate(42, mm3_64("shops_f_mannequin"), false);
            assert!(mannequin.excluded);
            assert_eq!(mannequin.category, "Mannequins");

            let protag = db.generate(42, mm3_64("player_story000_00"), true);
            assert!(!protag.excluded);
            assert_eq!(protag.category, "Player & Protagonists");

            let story = db.generate(42, mm3_64("cs_abe_gonzales"), true);
            assert!(!story.excluded);
            assert_eq!(story.category, "Story Characters");

            let human = db.generate(12345, mm3_64("s_m_x_aa_securityguard_00"), true);
            assert!(!human.excluded);
            assert!(!human.name.is_empty());
            assert!(!human.fact.is_empty());
            assert_eq!(human.category, "Security & Guards");

            let unknown = db.generate(99, 0x1122334455667788, false);
            assert!(!unknown.excluded);
            assert_eq!(unknown.category, "Default");
            assert!(!unknown.name.is_empty());
        }
    }

    #[test]
    fn mm3_64_matches_all_mannequins_protagonists_and_atms() {
        let expected_atms = [
            ("prop_am_atm_bankofliberty_01a", 0x12A9C71EF5A236F6u64),
            ("prop_am_atm_conv_01a", 0xB04DC47D9F146A23u64),
            ("prop_am_atm_generic_01a", 0xBE6C72B30FB3C7ADu64),
        ];
        for (model, hash) in expected_atms {
            assert_eq!(mm3_64(model), hash, "ATM hash mismatch for {}", model);
        }

        assert_eq!(mm3_64("player_story000_00"), 0x6B13B6B43F959856);
        assert_eq!(mm3_64("player_story000_01"), 0xFBF1DAE41545B75D);

        let mannequins = [
            ("shops_f_mannequin", 0x10B7A9C30AD012B5u64),
            ("shops_f_mannequin_head", 0xE00AB09B542CD384u64),
            ("shops_f_mannequin_upper", 0x3B25FAC19C2803AEu64),
            ("shops_f_mannequin_upper_nohead", 0xA0E5E0BADAE1F8D1u64),
            ("shops_f_mannequin_upper_nohead_noarms", 0x3DAAF0B2C6AEDD4Eu64),
            ("shops_f_mannequin_upper_nohead_nohands", 0x6F81EFA6509FE0E4u64),
            ("shops_f_mannequin_upper_nohead_short", 0xA6F2DC6CFA29C915u64),
            ("shops_f_mannequin_upper_short", 0x64634AF5143F2B02u64),
            ("shops_m_mannequin", 0xC95BB813D5A517D7u64),
            ("shops_m_mannequin_head", 0x04FC02DBEB6609F9u64),
            ("shops_m_mannequin_upper", 0x3DF1454645E078A6u64),
            ("shops_m_mannequin_upper_nohead", 0xAF5AC7ECB5B222AEu64),
            ("shops_m_mannequin_upper_nohead_nohands", 0x5846E28D5235E2F1u64),
            ("shops_m_mannequin_upper_nohead_short", 0xAF42F835B1358E45u64),
            ("shops_m_mannequin_upper_short", 0xDD012AF692224E08u64),
        ];
        let dir = Path::new(r"C:\Users\Ollie\.gemini\antigravity\scratch\vcOS\data");
        let db = ProfileDb::load_from_dir(dir);
        for (model, hash) in mannequins {
            assert_eq!(mm3_64(model), hash, "mannequin hash mismatch for {}", model);
            let prof = db.generate(7, hash, false);
            assert!(prof.excluded, "expected mannequin {} to be excluded", model);
            assert_eq!(prof.category, "Mannequins");
        }
    }
}
