/// The template "ShipmentDelay" of the SCO scenario analysis module: what if a
/// truck on the road is late, or does not arrive? The JSON below is the template
/// as the scenario analysis API of SCO takes it (POST /api/SC/scsam/v1/templates);
/// the installer puts it into SCO.
///
/// A run takes two context parameters: shipmentId, the truck, and days, the delays
/// to try ("1,2,3"). It gives one possibility per delay and one for the truck that
/// does not arrive, each with three impact results: DaysLate, BasketsLost and
/// RevenueLost. The code is AdventDesk.Scenario.Rules, the BPL
/// AdventDesk.Scenario.BasketsLost and the rule AdventDesk.Scenario.Comparator.
Class AdventDesk.Scenario.Template
{

/// The name of the template in SCO
Parameter NAME = "ShipmentDelay";

/// The delays a run tries when none are asked for, in days
Parameter DAYS = "1,2,3";

XData Definition [ MimeType = application/json ]
{
{
  "name": "ShipmentDelay",
  "transformation": {
    "name": "ShipmentDelayTransformation",
    "rules": [
      {
        "name": "ShipmentArrivesLate",
        "description": "The truck arrives some days after its committed date: its estimated arrival moves, in the snapshot",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).ArrivesLate()",
        "parameters": ["shipmentId"],
        "preprocessor": {
          "type": "ObjectScript",
          "expression": "##class(AdventDesk.Scenario.Rules).Delays()",
          "parameters": ["days"],
          "transformationParameterIdx": 2,
          "transformationParameter": "delayDays"
        },
        "callAction": "Advent Desk truck call"
      },
      {
        "name": "ShipmentDoesNotArrive",
        "description": "The truck does not arrive: the shipment and its lines leave the snapshot",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).DoesNotArrive()",
        "parameters": ["shipmentId"],
        "callAction": "Advent Desk truck call"
      }
    ]
  },
  "validation": {
    "name": "ShipmentDelayValidation",
    "rules": [
      {
        "name": "CheckShipmentOnTheRoad",
        "description": "The truck is on the road now",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).OnTheRoad()",
        "parameters": ["shipmentId"]
      },
      {
        "name": "CheckShipmentHasCommittedDate",
        "description": "A delay in days needs a committed date to count from",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).HasCommittedDate()",
        "parameters": ["shipmentId"]
      }
    ]
  },
  "impact": {
    "name": "ShipmentDelayImpact",
    "rules": [
      {
        "name": "DaysLate",
        "description": "Days after the committed date (after today for a truck past its date), empty when the truck does not arrive",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).DaysLate()",
        "parameters": ["shipmentId"]
      },
      {
        "name": "BasketsLost",
        "description": "Gift baskets of the plan that cannot be built by the horizon",
        "type": "BPL",
        "expression": "Advent Desk baskets lost",
        "parameters": ["shipmentId"]
      },
      {
        "name": "RevenueLost",
        "description": "What those baskets sell for, at their prices in the store orders",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).RevenueLost()",
        "parameters": ["shipmentId"]
      },
      {
        "name": "AtStake",
        "description": "The same in words, for the issue: SCO shows the last impact of a scenario there",
        "type": "ObjectScript",
        "expression": "##class(AdventDesk.Scenario.Rules).AtStake()",
        "parameters": ["shipmentId"]
      }
    ]
  },
  "recommendation": "AdventDesk.Scenario.Comparator",
  "transformationValidationRulesMapping": [
    {
      "transformationRuleName": "ShipmentArrivesLate",
      "validationRuleNames": ["CheckShipmentOnTheRoad", "CheckShipmentHasCommittedDate"]
    },
    {
      "transformationRuleName": "ShipmentDoesNotArrive",
      "validationRuleNames": ["CheckShipmentOnTheRoad"]
    }
  ]
}
}

/// The template as an object
ClassMethod Definition() As %DynamicObject
{
    set xdata = ##class(%Dictionary.CompiledXData).%OpenId($classname()_"||Definition")
    quit {}.%FromJSON(xdata.Data)
}

/// Puts the template into SCO. SCO does not take a changed transformation for a
/// template it has, so a template that differs from the definition here is
/// deleted and created again; one that is the same is left alone. changed says
/// whether SCO was given anything.
ClassMethod Install(Output changed As %Boolean) As %Status
{
    set sc = $$$OK, changed = 0
    // The SCO code sets the HTTP status of the response when it fails: not of ours
    new %request, %response
    try {
        set %request = ##class(%CSP.Request).%New(), %response = ##class(%CSP.Response).%New()
        set body = ..Definition(), mark = $system.Encryption.Base64Encode($system.Encryption.SHA1Hash(body.%ToJSON()))
        if ..Installed() {
            if ##class(AdventDesk.Config).Get("scenarioTemplate") = mark quit
        }
        // SCO keeps the parts of a deleted template, and takes no part twice
        do ..Remove(body)
        set answer = ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.Analytics.SAM.API.TemplateApiImpl).%New(), "CreateTemplate", body)
        if '$isobject(answer) && ($extract(answer) = "{") set answer = {}.%FromJSON(answer)
        if '$isobject(answer) || (answer.Status = "Error") || '..Installed() {
            set sc = $$$ERROR($$$GeneralError, "SCO did not take the scenario analysis template "_..#NAME_$select($isobject(answer): ": "_$select(answer.Message '= "": answer.Message, 1: answer.%ToJSON()), 1: ""))
            quit
        }
        do ##class(AdventDesk.Config).Set("scenarioTemplate", mark)
        set changed = 1
    } catch ex {
        set sc = ex.AsStatus()
    }
    quit sc
}

/// Takes the template and each of its parts out of SCO: the template, its
/// transformation, validation and impact, and their rules
ClassMethod Remove(body As %DynamicObject) [ Private ]
{
    do ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.Analytics.SAM.API.TemplateApiImpl).%New(), "DeleteTemplate", body.name)
    for part = "Transformation", "Validation", "Impact" {
        set component = body.%Get($zconvert(part, "L"))
        continue:'$isobject(component)
        do ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.Analytics.SAM.API.TemplateComponentApiImpl).%New(), "DeleteTemplateComponent", part, component.name)
        set iterator = component.rules.%GetIterator()
        while iterator.%GetNext(.index, .rule) {
            do ##class(AdventDesk.Analytics.Kpi).Quietly(##class(SC.Core.Analytics.SAM.API.RuleApiImpl).%New(), "DeleteRule", part_"Rule", rule.name)
        }
    }
}

/// Does SCO have the template?
ClassMethod Installed() As %Boolean
{
    set rs = ##class(%SQL.Statement).%ExecDirect(, "SELECT COUNT(*) AS templates FROM SC_Core_Analytics_SAM_Data.Template WHERE name = ? AND active = 1", ..#NAME)
    quit (rs.%SQLCODE = 0) && rs.%Next() && (rs.%Get("templates") > 0)
}

}
