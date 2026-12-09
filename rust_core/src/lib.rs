use std::ffi::{CStr, CString};
use std::os::raw::c_char;
use std::sync::OnceLock;

static ENGINE_READY: OnceLock<bool> = OnceLock::new();

#[no_mangle]
pub extern "C" fn browser_init(data_dir: *const c_char) -> bool {
    if data_dir.is_null() {
        return false;
    }
    let _dir = unsafe { CStr::from_ptr(data_dir) }.to_string_lossy().into_owned();
    // Load serialized adblock Engine + open SQLite DB inside _dir
    ENGINE_READY.get_or_init(|| true);
    true
}

#[no_mangle]
pub extern "C" fn browser_should_block(
    url: *const c_char,
    source_url: *const c_char,
    resource_type: *const c_char,
) -> bool {
    if url.is_null() || source_url.is_null() || resource_type.is_null() {
        return false;
    }
    let _url = unsafe { CStr::from_ptr(url) }.to_string_lossy();
    let _src = unsafe { CStr::from_ptr(source_url) }.to_string_lossy();
    let _kind = unsafe { CStr::from_ptr(resource_type) }.to_string_lossy();

    // Call adblock::Engine::check_network_request(...) here
    false
}

#[no_mangle]
pub extern "C" fn browser_start_download(
    url: *const c_char,
    dest_path: *const c_char,
) -> i64 {
    if url.is_null() || dest_path.is_null() {
        return -1;
    }
    let _url = unsafe { CStr::from_ptr(url) }.to_string_lossy().into_owned();
    let _dest = unsafe { CStr::from_ptr(dest_path) }.to_string_lossy().into_owned();

    // Spawn async reqwest download task and return new download ID
    1
}

#[no_mangle]
pub extern "C" fn browser_free_string(ptr: *mut c_char) {
    if !ptr.is_null() {
        unsafe { let _ = CString::from_raw(ptr); }
    }
}
