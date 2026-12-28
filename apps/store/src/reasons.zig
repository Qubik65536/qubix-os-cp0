//! Why something failed, in words short enough for a line of the screen.

/// A failure of an install, an update or a removal.
pub fn describe(problem: anyerror) []const u8 {
    return switch (problem) {
        error.ChecksumMismatch => "The checksum doesn't match.",
        error.WrongSize, error.TooBig => "The download has the wrong size.",
        error.NotSecure => "The address must start with https.",
        error.NameTaken => "Qubix OS uses this name itself.",
        error.HomeIsFull => "Home is full. Remove an app first.",
        error.FolderInTheWay => "That folder isn't this app. Rename it.",
        error.Timeout => "The store didn't answer in time.",
        error.FileNotFound => "The package is missing.",
        error.WrongApp, error.WrongVersion, error.NoAppConf => "The package isn't this app.",
        error.LongConf => "Its app.conf is over 2,048 bytes.",
        error.NoProgram => "The package has no program.",
        error.UnsafePath, error.LinkInPackage, error.TooManyFiles => "The package isn't allowed.",
        error.BrokenPackage, error.EndOfStream => "The package is broken.",
        error.CutShort => "The download broke off.",
        error.NoSpaceLeft, error.DiskQuota => "The disk is full.",
        error.AccessDenied, error.PermissionDenied, error.ReadOnlyFileSystem => "The apps folder can't be changed.",
        error.NoAppsFolder => "There is no apps folder.",
        error.NameTooLong => "The apps folder's path is too long.",
        error.NotAFile => "It isn't a file.",
        error.NotInstalled => "It isn't installed.",
        error.Changed => "It has changed, so it stays.",
        error.StoreIsBusy => "Another Store is changing apps.",
        error.TooManyOldCopies => "Too many old copies of it wait.",
        error.NotACatalogue => "It isn't a catalogue.",
        error.ConcurrencyUnavailable => "The system is busy. Close some apps.",
        error.TlsInitializationFailed, error.CertificateBundleLoadFailure => "Can't connect securely.",
        error.ConnectionRefused, error.ConnectionResetByPeer, error.ConnectionTimedOut, error.NetworkUnreachable, error.NetworkDown, error.HostUnreachable, error.UnknownHostName, error.NameServerFailure, error.NoAddressReturned, error.HttpConnectionClosing, error.TooManyHttpRedirects, error.HttpStatus => "Can't reach the store.",
        else => @errorName(problem),
    };
}

/// The same for a catalogue, which has no package and changes nothing.
pub fn describeLoading(problem: anyerror) []const u8 {
    return switch (problem) {
        error.FileNotFound, error.NotDir, error.HttpStatus => "It isn't there.",
        error.AccessDenied, error.PermissionDenied => "Reading it isn't allowed.",
        error.TooBig => "It is too large.",
        else => describe(problem),
    };
}

/// The same for the list of what is installed.
pub fn describeReading(problem: anyerror) []const u8 {
    return switch (problem) {
        error.NotDir => "The apps folder is a file.",
        error.IsDir => "It isn't a file.",
        error.StreamTooLong => "It is too large.",
        error.AccessDenied, error.PermissionDenied => "Reading it isn't allowed.",
        else => describe(problem),
    };
}
