"""Builds the shortcut Daydeck runs to read Apple Weather. Input: a place name. Output: one field per line."""
import plistlib, sys
W = "3B0E5C52-6F0B-4E0E-9B0B-6A1D5B1C7E01"
fields = [("temperature", "Temperature"), ("condition", "Condition"), ("high", "High"), ("low", "Low"), ("rain", "Precipitation Chance"), ("place", "Location")]
text, marks = "", {}
for key, prop in fields:
    text += key + "="
    marks["{%d, 1}" % len(text)] = {"OutputUUID": W, "Type": "ActionOutput", "OutputName": "Weather Conditions",
        "Aggrandizements": [{"Type": "WFPropertyVariableAggrandizement", "PropertyName": prop}]}
    text += "\ufffc\n"
T = "8C0B1B52-0D5D-4C57-8C0C-2B7F3E8A9D02"
flow = {
    "WFWorkflowMinimumClientVersionString": "900", "WFWorkflowMinimumClientVersion": 900, "WFWorkflowClientVersion": "1200",
    "WFWorkflowIcon": {"WFWorkflowIconStartColor": 463140863, "WFWorkflowIconGlyphNumber": 59845},
    "WFWorkflowTypes": [], "WFWorkflowImportQuestions": [], "WFQuickActionSurfaces": [], "WFWorkflowHasOutputFallback": False,
    "WFWorkflowHasShortcutInputVariables": True, "WFWorkflowInputContentItemClasses": ["WFStringContentItem", "WFGenericFileContentItem"],
    "WFWorkflowOutputContentItemClasses": ["WFStringContentItem"],
    "WFWorkflowActions": [
        {"WFWorkflowActionIdentifier": "is.workflow.actions.weather.currentconditions", "WFWorkflowActionParameters": {
            "UUID": W, "WFWeatherCustomLocation": {"Value": {"Type": "ExtensionInput"}, "WFSerializationType": "WFTextTokenAttachment"}}},
        {"WFWorkflowActionIdentifier": "is.workflow.actions.gettext", "WFWorkflowActionParameters": {
            "UUID": T, "WFTextActionText": {"Value": {"string": text, "attachmentsByRange": marks}, "WFSerializationType": "WFTextTokenString"}}},
        {"WFWorkflowActionIdentifier": "is.workflow.actions.output", "WFWorkflowActionParameters": {
            "WFOutput": {"Value": {"string": "\ufffc", "attachmentsByRange": {"{0, 1}": {"OutputUUID": T, "Type": "ActionOutput", "OutputName": "Text"}}}, "WFSerializationType": "WFTextTokenString"}}},
    ]}
plistlib.dump(flow, open(sys.argv[1], "wb"), fmt=plistlib.FMT_BINARY)
