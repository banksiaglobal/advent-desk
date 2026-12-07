/// The cube over the days of the humidity forecast (the SCO object HumidityDay),
/// which the SCO Business KPI WarehouseHumidityHigh stands on.
/// 
/// The object is added to the SCO data model by the installer, so its class does
/// not exist when the Advent Desk classes are compiled, and a cube class in the
/// source tree would not compile. Hence this class only holds the definition, and
/// Ensure() makes the cube class AdventDesk.Analytics.AdventDeskHumidity from it once
/// the object is there.
/// 
/// A day is judged against the application date, the threshold and the scenario in
/// use, so the cube is built again when one of them changes (AdventDesk.Analytics.Kpi).
Class AdventDesk.Analytics.HumidityCube
{

Parameter CUBE = "AdventDeskHumidity";

/// The class made by Ensure(). It carries the name of its cube, as the cubes of SCO do.
Parameter CUBECLASS = "AdventDesk.Analytics.AdventDeskHumidity";

XData Definition [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee" name="AdventDeskHumidity" displayName="Advent Desk humidity" description="Days of the humidity forecast for the warehouse: damp or normal on the application date" sourceClass="SC.Data.HumidityDay" countMeasureName="%COUNT" defaultListing="Days">
  <dimension name="Outlook" displayName="Outlook" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Outlook" displayName="Outlook" description="Damp, Normal, Later, Past, Not in use" sourceExpression="##class(AdventDesk.Analytics.Facts).Outlook(%source.forecastDate,%source.humidity,%source.scenario)"/>
    </hierarchy>
  </dimension>
  <dimension name="Day" displayName="Day" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Day" displayName="Day" sourceExpression="$extract(%source.forecastDate,1,10)" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Scenario" displayName="Scenario" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Scenario" displayName="Scenario" sourceProperty="scenario" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <dimension name="Location" displayName="Location" hasAll="false" type="data">
    <hierarchy name="H1">
      <level name="Location" displayName="Location id" sourceProperty="locationId" nullReplacement="Unknown"/>
    </hierarchy>
  </dimension>
  <measure name="HumidityAhead" displayName="Humidity ahead" description="Average humidity of a day the desk looks ahead to, percent. Empty for any other day" sourceExpression="##class(AdventDesk.Analytics.Facts).HumidityAhead(%source.forecastDate,%source.humidity,%source.scenario)" aggregate="MAX" type="number"/>
  <listing name="Days" displayName="Days" fieldList="uid,locationId,forecastDate,scenario,humidity,peakHumidity,source"/>
</cube>
}

/// The cube definition above as text
ClassMethod Definition() As %String
{
    set data = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Definition").Data
    do data.Rewind()
    quit data.Read(1000000)
}

/// Makes the cube class when it is not there, and again when the definition has changed
ClassMethod Ensure(Output made As %Boolean) As %Status
{
    set made = 0
    set source = ##class(AdventDesk.Weather.Forecast).#OBJECTCLASS
    if '##class(%Dictionary.CompiledClass).%ExistsId(source) quit $$$ERROR($$$GeneralError, "The object "_##class(AdventDesk.Weather.Forecast).#OBJECT_" is not in the SCO data model")
    set definition = ..Definition()
    if ##class(%Dictionary.CompiledClass).%ExistsId(..#CUBECLASS) && (..Current() = definition) quit $$$OK

    set sc = $$$OK
    try {
        set class = ##class(%Dictionary.ClassDefinition).%OpenId(..#CUBECLASS)
        if '$isobject(class) set class = ##class(%Dictionary.ClassDefinition).%New(..#CUBECLASS)
        set class.Super = "%DeepSee.CubeDefinition", class.ProcedureBlock = 1
        set class.DependsOn = source_",AdventDesk.Analytics.Facts"
        set class.Description = "Cube over the days of the humidity forecast. Made by "_$classname()_", which holds the definition: change it there."
        do class.Parameters.Clear(), class.XDatas.Clear()

        set parameter = ##class(%Dictionary.ParameterDefinition).%New()
        set parameter.Name = "DOMAIN", parameter.Default = "AdventDesk"
        $$$ThrowOnError(class.Parameters.Insert(parameter))

        set xdata = ##class(%Dictionary.XDataDefinition).%New()
        set xdata.Name = "Cube", xdata.XMLNamespace = "http://www.intersystems.com/deepsee"
        $$$ThrowOnError(xdata.Data.Write(definition))
        $$$ThrowOnError(class.XDatas.Insert(xdata))

        $$$ThrowOnError(class.%Save())
        $$$ThrowOnError($system.OBJ.Compile(..#CUBECLASS, "ck-d"))
        set made = 1
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// The definition the cube class was made from, "" when there is no such class
ClassMethod Current() As %String [ Private ]
{
    set xdata = ##class(%Dictionary.XDataDefinition).%OpenId(..#CUBECLASS_"||Cube")
    if '$isobject(xdata) quit ""
    do xdata.Data.Rewind()
    quit xdata.Data.Read(1000000)
}

}
