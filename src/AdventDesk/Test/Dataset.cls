/// Tests of the dataset download that the IPM installation uses
/// (AdventDesk.Setup.Dataset.Fetch). Nothing is downloaded here.
Class AdventDesk.Test.Dataset Extends %UnitTest.TestCase
{

Method TestSha256()
{
    set file = ##class(%File).TempFilename("txt")
    set stream = ##class(%Stream.FileBinary).%New()
    do stream.LinkToFile(file)
    do stream.Write("abc")
    do $$$AssertStatusOK(stream.%Save(), "a file with three bytes")
    kill stream
    do $$$AssertEquals(##class(AdventDesk.Setup.Dataset).Sha256(file), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "SHA-256 of abc, in lower-case hexadecimal")
    do ##class(%File).Delete(file)
    do $$$AssertEquals(##class(AdventDesk.Setup.Dataset).Sha256(file), "", "no file, no checksum")
}

/// The class and scripts/fetch-dataset.sh must download the same files of the same
/// commit. The script is only there when Advent Desk was installed from the repository.
Method TestSameDatasetAsTheScript()
{
    set own = ##class(AdventDesk.Setup.OwnDataset).KnownDir()
    set scripts = $select(own = "": "", 1: ##class(%File).NormalizeDirectory("../scripts", own))
    if (scripts = "") || '##class(%File).Exists(scripts_"dataset.sha256") {
        do $$$LogMessage("scripts/ is not on this server (installed from a package), nothing to compare")
        quit
    }

    set expected = ""
    set file = ##class(%Stream.FileCharacter).%New()
    do file.LinkToFile(scripts_"dataset.sha256")
    while 'file.AtEnd {
        set line = $zstrip(file.ReadLine(), "<>W")
        if line '= "" set expected = expected_$listbuild(line)
    }
    set actual = ""
    set sums = ##class(%Dictionary.CompiledXData).%OpenId("AdventDesk.Setup.Dataset||Checksums").Data
    do sums.Rewind()
    while 'sums.AtEnd {
        set line = $zstrip(sums.ReadLine(), "<>W")
        if line '= "" set actual = actual_$listbuild(line)
    }
    do $$$AssertEquals($listlength(actual), 17, "seventeen files")
    do $$$AssertEquals($listtostring(actual, "|"), $listtostring(expected, "|"), "the checksums of scripts/dataset.sha256")

    set ref = ""
    set script = ##class(%Stream.FileCharacter).%New()
    do script.LinkToFile(scripts_"fetch-dataset.sh")
    while 'script.AtEnd {
        set line = script.ReadLine()
        if line [ "DATASET_REF:-" set ref = $piece($piece(line, "DATASET_REF:-", 2), "}", 1) quit
    }
    do $$$AssertEquals(##class(AdventDesk.Setup.Dataset).#REF, ref, "the commit of scripts/fetch-dataset.sh")
}

}
