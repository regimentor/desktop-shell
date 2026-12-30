function rows(cards) {
    const result = []
    for (const card of cards) {
        if (!card.name?.startsWith("bluez_card.")) continue
        const label = card.properties?.["device.description"] || card.name
        for (const [id, profile] of Object.entries(card.profiles || {})) {
            if (!/^(a2dp[-_]sink|headset[-_]head[-_]unit|handsfree[-_]head[-_]unit|hfp|hsp)/i.test(id)) continue
            if (profile.available === false || profile.available === "no") continue
            const family = id.startsWith("a2dp") ? "A2DP" : id.includes("hsp") ? "HSP" : "HFP"
            result.push({card: card.name, id, current: card.active_profile === id,
                title: label + " · " + family, description: profile.description || id})
        }
    }
    return result
}
