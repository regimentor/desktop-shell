// BlueZ Device1 properties in busctl --json=short GetManagedObjects.
// Bluetooth SIG Assigned Numbers: Class of Device, Appearance, services, company IDs.
const companies = {
    6: "Microsoft", 10: "Cambridge Silicon Radio", 15: "Broadcom", 76: "Apple", 89: "Nordic Semiconductor",
    117: "Samsung", 135: "Garmin", 224: "Google", 240: "PayPal", 301: "Sony",
    343: "Huami", 637: "Huawei"
}

function category(d) {
    const services = d.UUIDs?.data || []
    if (services.includes("00001826-0000-1000-8000-00805f9b34fb")) return "fitness"
    const appearance = d.Appearance?.data
    const hid = {961: "input-keyboard", 962: "input-mouse", 963: "input-gaming", 964: "input-gaming"}
    if (hid[appearance]) return hid[appearance]
    const basic = {1: "phone", 2: "computer", 3: "watch", 13: "heart"}
    if (basic[appearance >> 6]) return basic[appearance >> 6]
    const code = d.Class?.data || 0
    const major = (code >> 8) & 31
    const minor = (code >> 2) & 63
    if (major === 4) {
        if (minor === 5) return "audio-speakers"
        if (minor === 6) return "audio-headphones"
        if (minor === 1 || minor === 2) return "audio-headset"
        if (minor === 4) return "audio-input-microphone"
    }
    if (major === 5 && [1, 2].includes(minor & 15)) return "input-gaming"
    if (d.Icon?.data) return d.Icon.data
    return ({1: "computer", 2: "phone", 4: "audio-card", 5: "input"})[major] || ""
}

function snapshot(text) {
    const objects = JSON.parse(text).data[0]
    const details = {}
    const levels = {}
    for (const path of Object.keys(objects)) {
        const d = objects[path]["org.bluez.Device1"]
        if (!d) continue
        const ids = Object.keys(d.ManufacturerData?.data || {})
        const company = ids.map(id => companies[id]).filter(Boolean).join(", ")
        details[path] = {icon: category(d), company}
        const rssi = d.RSSI?.data
        if (Number.isInteger(rssi) && rssi >= -127 && rssi <= 20) levels[path] = rssi
    }
    return {details, levels}
}
