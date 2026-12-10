//! Encrypted password vault.
//!
//! The master password is stretched with Argon2id into a 256-bit key.
//! Every saved password is encrypted with AES-256-GCM and a fresh nonce.
//! The key lives only in memory while the vault is unlocked.

use aes_gcm::aead::{Aead, KeyInit};
use aes_gcm::{Aes256Gcm, Nonce};
use argon2::Argon2;
use base64::{engine::general_purpose::STANDARD, Engine as _};
use rand::RngCore;

use crate::store::VaultMeta;

const KEY_LEN: usize = 32;
const VERIFIER: &str = "infinity-vault-ok";

pub type Key = [u8; KEY_LEN];

#[derive(Default)]
pub struct Vault {
    key: Option<Key>,
}

impl Vault {
    pub fn unlocked(key: Key) -> Self {
        Self { key: Some(key) }
    }

    pub fn is_unlocked(&self) -> bool {
        self.key.is_some()
    }

    pub fn key(&self) -> Option<Key> {
        self.key
    }
}

pub fn random_bytes(n: usize) -> Vec<u8> {
    let mut bytes = vec![0u8; n];
    rand::rngs::OsRng.fill_bytes(&mut bytes);
    bytes
}

pub fn b64(bytes: &[u8]) -> String {
    STANDARD.encode(bytes)
}

pub fn unb64(text: &str) -> Result<Vec<u8>, String> {
    STANDARD.decode(text).map_err(|e| e.to_string())
}

pub fn derive_key(password: &str, salt: &[u8]) -> Result<Key, String> {
    let mut key = [0u8; KEY_LEN];
    Argon2::default()
        .hash_password_into(password.as_bytes(), salt, &mut key)
        .map_err(|e| e.to_string())?;
    Ok(key)
}

pub fn encrypt(key: &Key, plaintext: &[u8]) -> Result<(Vec<u8>, Vec<u8>), String> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|e| e.to_string())?;
    let nonce = random_bytes(12);
    let ciphertext = cipher
        .encrypt(Nonce::from_slice(&nonce), plaintext)
        .map_err(|e| e.to_string())?;
    Ok((nonce, ciphertext))
}

pub fn decrypt(key: &Key, nonce: &[u8], ciphertext: &[u8]) -> Result<Vec<u8>, String> {
    let cipher = Aes256Gcm::new_from_slice(key).map_err(|e| e.to_string())?;
    cipher
        .decrypt(Nonce::from_slice(nonce), ciphertext)
        .map_err(|e| e.to_string())
}

pub fn create(master: &str) -> Result<(VaultMeta, Key), String> {
    let salt = random_bytes(16);
    let key = derive_key(master, &salt)?;
    let (nonce, ciphertext) = encrypt(&key, VERIFIER.as_bytes())?;
    let meta = VaultMeta {
        salt: b64(&salt),
        nonce: b64(&nonce),
        verifier: b64(&ciphertext),
        created_at: crate::store::now_millis(),
    };
    Ok((meta, key))
}

pub fn unlock(master: &str, meta: &VaultMeta) -> Result<Key, String> {
    let salt = unb64(&meta.salt)?;
    let key = derive_key(master, &salt)?;
    let nonce = unb64(&meta.nonce)?;
    let verifier = unb64(&meta.verifier)?;
    let plain = decrypt(&key, &nonce, &verifier)
        .map_err(|_| "Wrong master password.".to_string())?;
    if plain == VERIFIER.as_bytes() {
        Ok(key)
    } else {
        Err("Wrong master password.".to_string())
    }
}
