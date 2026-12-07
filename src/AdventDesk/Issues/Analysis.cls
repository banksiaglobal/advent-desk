/// The issue analysis process of Advent Desk, an item of the SCO production.
/// SCO sends it every new issue of a KPI that names it as its analysis service,
/// and every issue logged with POST /issues. It looks at what the issue is about
/// and writes a recommendation into the SCO issue analysis: the "SCO suggests"
/// line of the Issues screen.
Class AdventDesk.Issues.Analysis Extends Ens.BusinessProcessBPL [ ClassType = persistent, DependsOn = AdventDesk.Issues.Context ]
{

/// BPL Definition
XData BPL [ XMLNamespace = "http://www.intersystems.com/bpl" ]
{
<process language='objectscript' request='SC.Core.BP.Message.IssueAnalysisRequest' response='Ens.Response' contextsuperclass='AdventDesk.Issues.Context' height='2000' width='2000' >
<sequence xend='200' yend='350' >
<scope name='Analyse the issue' xpos='200' ypos='250' xend='200' yend='900' >
<code name='Load the issue' xpos='200' ypos='350' >
<![CDATA[ do context.Load(request)]]>
</code>
<switch name='What is it about?' xpos='200' ypos='450' xend='200' yend='700' >
<case condition='context.kind = "expiry"' name='An expired lot' >
<code name='Lot and what to pack next' xpos='335' ypos='600' >
<![CDATA[ do context.AdviseLot()]]>
</code>
</case>
<case condition='context.kind = "supplier"' name='A late supplier' >
<code name='Deliveries of the week' xpos='605' ypos='600' >
<![CDATA[ do context.AdviseSupplier()]]>
</code>
</case>
<case condition='context.kind = "humidity"' name='A damp day' >
<code name='Forecast and soft goods' xpos='875' ypos='600' >
<![CDATA[ do context.AdviseHumidity()]]>
</code>
</case>
<case condition='context.kind = "basket"' name='A basket at risk' >
<code name='Parts, shelf and trucks' xpos='1145' ypos='600' >
<![CDATA[ do context.AdviseBasket()]]>
</code>
</case>
<default name='Anything else: no advice' />
</switch>
<code name='Save the recommendation' xpos='200' ypos='800' >
<![CDATA[ do context.Save()]]>
</code>
<faulthandlers>
<catchall name='The analysis failed' xpos='200' ypos='350' xend='200' yend='550' >
<code name='Mark the analysis failed' xpos='200' ypos='450' >
<![CDATA[ do context.Fail()]]>
</code>
</catchall>
</faulthandlers>
</scope>
</sequence>
</process>
}

}
