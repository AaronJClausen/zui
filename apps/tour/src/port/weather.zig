/// A front passing over the port: its wind rises, holds and eases.
pub const Front = struct {
    starts_at: u32,
    rises_seconds: u32,
    holds_seconds: u32,
    eases_seconds: u32,
    /// Above the base wind at its height, in tenths of a knot.
    peak_wind: u16,
    /// The most a gust adds at its height, in tenths of a knot.
    gusts: u16 = 0,
    waves_centimetres: u16 = 0,
    /// The wind's direction while it blows, in degrees it comes from.
    direction_degrees: u16 = 250,

    pub fn endsAt(front: Front) u32 {
        return front.starts_at + front.rises_seconds + front.holds_seconds + front.eases_seconds;
    }

    /// How hard it blows at `seconds`, in thousandths of its height.
    pub fn strengthAt(front: Front, seconds: u32) u32 {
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
    /// Tenths of a knot.
    wind: u16 = 0,
    /// The wind with this tick's gust, in tenths of a knot.
    gust: u16 = 0,
    direction_degrees: u16 = 0,
    waves_centimetres: u16 = 0,
};
