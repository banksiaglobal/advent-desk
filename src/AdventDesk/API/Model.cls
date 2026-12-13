/// What the late-delivery model said against what happened.
/// 
/// GET /model/late-delivery/accuracy?weeks=N compares the chance the model gave a
/// supply shipment before it arrived with how it arrived, for the deliveries of the
/// last N weeks, and says in words which deliveries it could compare honestly
/// (AdventDesk.ML.Accuracy).
Class AdventDesk.API.Model Extends AdventDesk.API.Base
{

ClassMethod LateDeliveryAccuracy() As %Status
{
    set weeks = $get(%request.Data("weeks", 1))
    if weeks = "" set weeks = ##class(AdventDesk.ML.Accuracy).#DEFAULTWEEKS
    if (weeks '? 1.2N) || (weeks < 1) || (weeks > ##class(AdventDesk.ML.Accuracy).#MAXWEEKS) {
        quit ..BadRequest("weeks is a whole number from 1 to "_##class(AdventDesk.ML.Accuracy).#MAXWEEKS_".")
    }
    quit ..Send(##class(AdventDesk.ML.Accuracy).Body(+weeks))
}

}
