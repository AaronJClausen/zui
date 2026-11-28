const zui = @import("zui");

/// What a catalog could not do as asked. What fits is kept, the rest is
/// counted here, and nothing is corrupted.
pub const Diagnostics = struct {
    /// The selected tag has no catalog of its own, so a less specific one is shown.
    unmatched_locale: bool = false,
    /// Keys of the current chain that a loaded catalog lacked or refused.
    fallbacks: u32 = 0,
    /// Since `init`.
    refused_catalogs: u32 = 0,
    /// Since `init`.
    messages_too_long: u32 = 0,
    /// Text arguments longer than their placeholder, since `init`.
    cut_arguments: u32 = 0,
    /// Numbers and dates it could not write as given, since `init`.
    out_of_range: u32 = 0,
    first_refusal: ?Refusal = null,

    pub const Refusal = struct {
        tag: zui.Locale,
        /// The compile-time check's message, cut to fit.
        reason: [160]u8,
        reason_len: u8,

        pub fn text(self: *const Refusal) []const u8 {
            return self.reason[0..self.reason_len];
        }
    };

    /// For an application that stops on a refused catalog or message
    /// (`CatalogRefused`), or on an argument cut or out of range
    /// (`CapacityExceeded`).
    pub fn check(self: *const Diagnostics) error{ CatalogRefused, CapacityExceeded }!void {
        if (self.refused_catalogs != 0 or self.messages_too_long != 0) return error.CatalogRefused;
        if (self.cut_arguments != 0 or self.out_of_range != 0) return error.CapacityExceeded;
    }
};
