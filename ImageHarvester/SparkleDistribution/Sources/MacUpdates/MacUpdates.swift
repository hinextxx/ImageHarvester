// Keep the binary dependency out of iOS builds of the shared app target.
#if os(macOS)
    import Sparkle
#endif
