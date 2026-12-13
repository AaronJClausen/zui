/// A front passing over the port: its wind rises, holds and eases.
pub const Front = struct {
    starts_at: u32,
    rises_seconds: u32,
    holds_seconds: u32,
    eases_seconds: u32,
    peak_wind_deciknots: u16,
    gusts_deciknots: u16 = 0,
    waves_centimetres: u16 = 0,
    /// The wind's direction while it blows, in degrees it comes from.
    direction_degrees: u16 = 250,

    pub fn endsAt(front: Front) u32 {
        return front.starts_at + front.rises_seconds + front.holds_seconds + front.eases_seconds;
    }

    pub fn strengthPermilleAt(front: Front, seconds: u32) u32 {
        if (seconds < front.starts_at or seconds >= front.endsAt()) return 0;
        const into = seconds - front.starts_at;
        if (into < front.rises_seconds) return into * 1000 / front.rises_seconds;
        if (into < front.rises_seconds + front.holds_seconds) return 1000;
        const easing = into - front.rises_seconds - front.holds_seconds;
        return 1000 - easing * 1000 / front.eases_seconds;
    }
};

/// What the port's weather station reads.
pub const Weather = struct {
    wind_deciknots: u16 = 0,
    gusting_wind_deciknots: u16 = 0,
    direction_degrees: u16 = 0,
    waves_centimetres: u16 = 0,
};
