/// IntegratedML predictions as functions for Business Rules and Data Transformations.
/// 
/// A class that extends Ens.Rule.FunctionSet adds its methods to the function list of
/// the rule editor and of the DTL editor, so a prediction is used there like any
/// other function, without writing IntegratedML SQL:
/// 
///   MLProbability("LateDelivery", source.ShipmentId, "shipmentId") >= 0.5
/// 
/// The table the record is read from is the one the model was created on. Pass
/// another table as the last argument to score a record that lives elsewhere.
/// A function returns "" when the model or the record does not exist: a rule
/// should not fail because a prediction is not available.
Class AdventDesk.RealTimeML.Functions Extends Ens.Rule.FunctionSet
{

/// Probability, 0 to 1, that the model's target is Value for the record whose
/// KeyColumn equals Key
ClassMethod MLProbability(Model As %String, Key As %String, KeyColumn As %String, Value As %String = "1", Table As %String = "") As %Numeric [ Final ]
{
    set sc = ##class(AdventDesk.RealTimeML.Engine).Ask(Model, Key, KeyColumn, Value, Table, .result)
    quit $select($$$ISOK(sc) && result("found"): result("probability"), 1: "")
}

/// The value the model predicts for the record whose KeyColumn equals Key
ClassMethod MLPredict(Model As %String, Key As %String, KeyColumn As %String, Table As %String = "") As %String [ Final ]
{
    set sc = ##class(AdventDesk.RealTimeML.Engine).Ask(Model, Key, KeyColumn, "", Table, .result)
    quit $select($$$ISOK(sc) && result("found"): result("predicted"), 1: "")
}

}
