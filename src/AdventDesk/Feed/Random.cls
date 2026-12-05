/// A small deterministic random number generator (Lehmer, the "minimal standard").
/// The daily feed must produce the same data for the same day on every machine,
/// so it never uses $random: every draw comes from a generator seeded with a string.
Class AdventDesk.Feed.Random Extends %RegisteredObject
{

Property State As %Integer [ Private ];

Method %OnNew(seed As %String = "") As %Status
{
    set ..State = (..Hash(seed) # 2147483646) + 1
    // The first values of a Lehmer generator depend weakly on the seed, skip a few
    for i = 1:1:3 do ..Next()
    quit $$$OK
}

/// A stable number for a string, the same on every platform
ClassMethod Hash(text As %String) As %Integer
{
    quit $zcrc(text, 7)
}

/// The next raw value, 1 to 2147483646
Method Next() As %Integer
{
    set ..State = (..State * 48271) # 2147483647
    quit ..State
}

/// An integer from 0 to n - 1
Method Int(n As %Integer) As %Integer
{
    if n <= 1 quit 0
    quit (..Next() * n) \ 2147483647
}

/// An integer from low to high, both included
Method Between(low As %Integer, high As %Integer) As %Integer
{
    quit low + ..Int(high - low + 1)
}

}
