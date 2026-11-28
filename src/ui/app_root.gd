class_name SoeAppRoot
extends Control

@export var campaign_database_path: String = "user://scribe_of_eras.sqlite"

var active_campaign_context: Dictionary = {}
var _catalog: ContentCatalog
var _database: CampaignDB
var _campaign_setup: CampaignSetup
var _rng: SimRng
var _clock: SimClock
var _era: EraDef

@onready var _state_chart: StateChart = %StateChart
@onready var _title_screen: Control = %TitleScreen
@onready var _begin_button: Button = %BeginButton
@onready var _char_gen: CharGenPresenter = %CharGenPresenter
@onready var _active_campaign_screen: Control = %ActiveCampaignScreen
@onready var _campaign_status: Label = %CampaignStatus
@onready var _title_state: AtomicState = %Title
@onready var _intro_state: AtomicState = %Intro
@onready var _character_creation_state: AtomicState = %CharacterCreation
@onready var _active_campaign_state: AtomicState = %ActiveCampaign


func _ready() -> void:
	_apply_font_fallbacks()
	_title_state.state_entered.connect(_show_title)
	_intro_state.state_entered.connect(_show_intro)
	_character_creation_state.state_entered.connect(_show_character_creation)
	_active_campaign_state.state_entered.connect(_show_active_campaign)
	_begin_button.pressed.connect(_on_begin_pressed)
	_char_gen.campaign_created.connect(_on_campaign_created)
	_char_gen.cancel_requested.connect(_on_cancel_character_creation)
	if not _initialize_services():
		_begin_button.disabled = true
		_campaign_status.text = "The campaign services could not be initialized."


func _exit_tree() -> void:
	if _database != null and _database.is_open():
		_database.close_database()


func _initialize_services() -> bool:
	_catalog = ContentCatalog.new()
	if not _catalog.load_from_group_path("res://content/content_group.tres"):
		push_error("Unable to load the authored content group.")
		return false
	_era = _get_first_era()
	if _era == null:
		push_error("The content catalog does not contain an era.")
		return false
	_database = CampaignDB.new()
	if not _database.open_database(campaign_database_path):
		push_error("Unable to open the campaign database.")
		return false
	_campaign_setup = CampaignSetup.new()
	if not _campaign_setup.configure(_database, _catalog):
		push_error("CampaignSetup rejected the current content catalog.")
		return false
	_rng = SimRng.new()
	_clock = SimClock.new()
	if not _char_gen.configure(_catalog, _era.id, _campaign_setup, _rng, _clock):
		push_error("Character creation could not read the EraDef metadata.")
		return false
	return true


func _get_first_era() -> EraDef:
	var eras: Array[EraDef] = []
	for era_id: StringName in _catalog.eras:
		eras.append(_catalog.eras[era_id])
	eras.sort_custom(
		func(left: EraDef, right: EraDef) -> bool: return left.order_index < right.order_index
	)
	return eras[0] if not eras.is_empty() else null


func _apply_font_fallbacks() -> void:
	var body_value: Resource = load("res://assets/fonts/AtkinsonHyperlegible-Regular.ttf")
	var cuneiform_value: Resource = load("res://assets/fonts/NotoSansCuneiform-Regular.ttf")
	if not body_value is FontFile or not cuneiform_value is FontFile:
		push_error("The readable body font or Cuneiform fallback font is unavailable.")
		return
	var body_font: FontFile = body_value
	var cuneiform_font: FontFile = cuneiform_value
	var fallbacks: Array[Font] = [cuneiform_font]
	body_font.fallbacks = fallbacks
	var app_theme: Theme = Theme.new()
	app_theme.default_font = body_font
	theme = app_theme


func _show_title() -> void:
	_title_screen.show()
	_char_gen.hide()
	_active_campaign_screen.hide()


func _show_intro() -> void:
	_title_screen.hide()
	_char_gen.hide()
	_active_campaign_screen.hide()
	var dialogue_path: String = str(_era.metadata.get("intro_dialogue_path", ""))
	if dialogue_path.is_empty():
		push_error("The selected EraDef does not declare an intro dialogue path.")
		return
	var dialogue_resource: DialogueResource = load(dialogue_path) as DialogueResource
	if dialogue_resource == null:
		push_error("The EraDef intro dialogue could not be loaded: %s" % dialogue_path)
		return
	var balloon_node: Node = DialogueManager.show_dialogue_balloon_scene(
		"res://src/ui/dialogue/soe_dialogue_balloon.tscn", dialogue_resource, "start", [self]
	)
	if not balloon_node is SoeDialogueBalloon:
		push_error("Dialogue Manager did not create the custom SoE balloon.")
		return
	var balloon: SoeDialogueBalloon = balloon_node
	balloon.apply_theme(theme)
	balloon.finished.connect(_on_intro_finished)


func _show_character_creation() -> void:
	_title_screen.hide()
	_active_campaign_screen.hide()
	_char_gen.show()


func _show_active_campaign() -> void:
	_title_screen.hide()
	_char_gen.hide()
	_active_campaign_screen.show()
	var actor_name: String = str(active_campaign_context.get("actor_name", ""))
	var career_name: String = str(active_campaign_context.get("career_name", ""))
	_campaign_status.text = (
		"%s — %s. The campaign context is ready for the desk." % [actor_name, career_name]
	)


func _on_begin_pressed() -> void:
	_state_chart.send_event(&"begin_intro")


func _on_intro_finished() -> void:
	_state_chart.send_event(&"intro_complete")


func _on_campaign_created(options: Dictionary) -> void:
	active_campaign_context = options.duplicate(true)
	active_campaign_context["database"] = _database
	active_campaign_context["catalog"] = _catalog
	active_campaign_context["campaign_setup"] = _campaign_setup
	active_campaign_context["rng"] = _rng
	active_campaign_context["clock"] = _clock
	active_campaign_context["era_def"] = _era
	var career_id: StringName = StringName(str(options.get("career_def_id", "")))
	var institution_id: StringName = StringName(str(options.get("institution_def_id", "")))
	var career: CareerDef = _catalog.careers.get(career_id)
	var institution: InstitutionDef = _catalog.institutions.get(institution_id)
	active_campaign_context["career_def"] = career
	active_campaign_context["institution_def"] = institution
	active_campaign_context["career_name"] = career.display_name if career != null else ""
	_state_chart.send_event(&"campaign_created")


func _on_cancel_character_creation() -> void:
	_state_chart.send_event(&"return_to_title")
