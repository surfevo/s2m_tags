#pragma semicolon 1
#pragma newdecls required

#include <source2mod/api>

#define MAX_SLOTS             64
#define MAX_TAG_LEN           128
#define MAX_COLOR_LEN         32
#define MAX_FORMAT_LEN        256
#define MAX_PERM_LEN          64
#define MAX_CLAN_MEM_BYTES    64
#define MAX_CLAN_STR_LEN      32
#define MAX_CONFIG_BYTES      65536
#define KEY_BLOCK_CELLS       16      // 64 bytes per string key in ArrayList

#define TEAM_NONE             0
#define TEAM_SPEC             1
#define TEAM_T                2
#define TEAM_CT               3

enum struct TagRule
{
	char permission[MAX_PERM_LEN];
	bool append;
	char scoreTag[MAX_TAG_LEN];
	char chatTag[MAX_TAG_LEN];
	char nameColor[MAX_COLOR_LEN];
	char chatColor[MAX_COLOR_LEN];
}

enum struct ClientTagState
{
	bool hasOverride;
	char overrideScoreTag[MAX_TAG_LEN];
	char overrideChatTag[MAX_TAG_LEN];
	char overrideNameColor[MAX_COLOR_LEN];
	char overrideChatColor[MAX_COLOR_LEN];

	char resolvedScoreTag[MAX_TAG_LEN];
	char resolvedChatTag[MAX_TAG_LEN];
	char resolvedNameColor[MAX_COLOR_LEN];
	char resolvedChatColor[MAX_COLOR_LEN];

	bool clanModified;
	SchemaObject origClanPtr;
}

public Plugin myinfo =
{
	name        = "S2M Tags",
	author      = "Source2Mod",
	description = "JSON-driven Scoreboard & Chat Tag plugin with hybrid badges, placeholders, and Native API",
	version     = "1.0.0",
	url         = ""
};

// Settings
bool g_bProtectScoreTag = true;
bool g_bApplyToBots = false;
char g_szBadgeSeparator[16] = " ";

// Prefixes & team names
char g_szPrefixDead[64]     = "{grey}*ÖLÜ* ";
char g_szPrefixTeamT[64]    = "{gold}(T) ";
char g_szPrefixTeamCT[64]   = "{lightblue}(CT) ";
char g_szPrefixTeamSpec[64] = "{grey}(İzleyici) ";
char g_szPrefixTeamNone[64] = "";

char g_szTeamNameT[32]      = "T";
char g_szTeamNameCT[32]     = "CT";
char g_szTeamNameSpec[32]   = "SPEC";
char g_szTeamNameNone[32]   = "";

// Chat format templates
char g_szFormatAllChat[MAX_FORMAT_LEN]  = " {dead}{tag}{name_color}{name}{default}: {chat_color}{message}";
char g_szFormatTeamChat[MAX_FORMAT_LEN] = " {dead}{team_prefix}{tag}{name_color}{name}{default}: {chat_color}{message}";

// Rules
TagRule g_DefaultRule;
ArrayList g_hPermRules = null;      // ArrayList of TagRule
StringMap g_hSteamIdRules = null;   // SteamID64 -> TagRule

// Per-client state (indexed by slot 0..63)
ClientTagState g_ClientState[MAX_SLOTS];
Source2ModMemoryBlock g_ClanMem[MAX_SLOTS];
StringMap g_ClientBadges[MAX_SLOTS];
ArrayList g_ClientBadgeKeys[MAX_SLOTS];
StringMap g_ClientPlaceholders[MAX_SLOTS];
ArrayList g_ClientPlaceholderKeys[MAX_SLOTS];

int g_iClanOffset = -1;

static const char g_szColorTokens[][] =
{
	"{default}",
	"{white}",
	"{darkred}",
	"{team}",
	"{green}",
	"{lightgreen}",
	"{lime}",
	"{red}",
	"{lightred}",
	"{grey}",
	"{gray}",
	"{yellow}",
	"{olive}",
	"{grey2}",
	"{silver}",
	"{lightblue}",
	"{blue}",
	"{darkblue}",
	"{bluegrey}",
	"{magenta}",
	"{purple}",
	"{coral}",
	"{lightred2}",
	"{gold}",
	"{orange}"
};

static const char g_szColorBytes[][] =
{
	"\x01",
	"\x01",
	"\x02",
	"\x03",
	"\x04",
	"\x05",
	"\x06",
	"\x07",
	"\x07",
	"\x08",
	"\x08",
	"\x09",
	"\x09",
	"\x0A",
	"\x0A",
	"\x0B",
	"\x0B",
	"\x0C",
	"\x0D",
	"\x0E",
	"\x0E",
	"\x0F",
	"\x0F",
	"\x10",
	"\x10"
};

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	Source2ModNatives.CreateNative("Tags_SetOverride", Native_SetOverride);
	Source2ModNatives.CreateNative("Tags_ClearOverride", Native_ClearOverride);
	Source2ModNatives.CreateNative("Tags_SetExtraBadge", Native_SetExtraBadge);
	Source2ModNatives.CreateNative("Tags_ClearExtraBadge", Native_ClearExtraBadge);
	Source2ModNatives.CreateNative("Tags_SetPlaceholder", Native_SetPlaceholder);
	Source2ModNatives.CreateNative("Tags_ClearPlaceholder", Native_ClearPlaceholder);
	Source2ModNatives.CreateNative("Tags_GetScoreTag", Native_GetScoreTag);
	Source2ModNatives.CreateNative("Tags_GetChatTag", Native_GetChatTag);
	Source2ModNatives.CreateNative("Tags_RefreshClient", Native_RefreshClient);
	Source2ModNatives.CreateNative("Tags_ReloadConfig", Native_ReloadConfig);

	Source2ModNatives.RegisterLibrary("s2m_tags");
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_hPermRules = new ArrayList(sizeof(TagRule));
	g_hSteamIdRules = new StringMap();

	for (int i = 0; i < MAX_SLOTS; i++)
	{
		g_ClanMem[i] = new Source2ModMemoryBlock(MAX_CLAN_MEM_BYTES);
		g_ClientBadges[i] = new StringMap();
		g_ClientBadgeKeys[i] = new ArrayList(KEY_BLOCK_CELLS);
		g_ClientPlaceholders[i] = new StringMap();
		g_ClientPlaceholderKeys[i] = new ArrayList(KEY_BLOCK_CELLS);
		ResetClientState(i);
	}

	g_iClanOffset = Source2ModSchema.GetOffset("CCSPlayerController", "m_szClan");
	if (g_iClanOffset < 0)
	{
		Source2ModApi.Log("Warning: Could not resolve CCSPlayerController::m_szClan offset. Scoreboard tags disabled.");
	}

	LoadTagsConfig();

	// Commands
	Source2ModCommands.RegisterConCommand("tags_reload", Cmd_ReloadTags, "tags.reload");
	Source2ModCommands.RegisterConCommand("reloadtags", Cmd_ReloadTags, "tags.reload");

	// Chat message hook (UM_SayText2)
	Source2ModNetworkMessages.HookServerMessage(OnSayText2, UM_SayText2);

	// Client lifecycle & protection hooks
	Source2ModHooks.Hook(HookPoint_ClientPutInServer, Hook_ClientPutInServer, true);
	Source2ModHooks.Hook(HookPoint_ClientDisconnect, Hook_ClientDisconnect, false);
	Source2ModHooks.Hook(HookPoint_ClientSettingsChanged, Hook_ClientSettingsChanged, true);

	// Game events for scoreboard tag refresh/protection
	Source2ModEvents.HookGameEvent("player_spawn", Event_PlayerRefresh, true);
	Source2ModEvents.HookGameEvent("player_team", Event_PlayerRefresh, true);
	Source2ModEvents.HookGameEvent("round_start", Event_RoundStart, true);

	// Refresh already connected players (hot-reload support)
	RefreshAllClients();
}

public void OnPluginEnd()
{
	// Restore original m_szClan pointers before our Source2ModMemoryBlock handles are freed
	if (g_iClanOffset >= 0)
	{
		int maxSlots = GetActiveMaxSlots();
		for (int i = 0; i < maxSlots; i++)
		{
			RestoreClientClanPointer(i);
		}
	}
}

public void Source2Mod_OnClientAuthorized(CPlayerSlot slot, const char[] steamId)
{
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return;

	RefreshClient(s);
}

public void Source2Mod_OnPermissionsChanged(const char[] steamId)
{
	if (Source2ModUtils.Equal(steamId, "0") || steamId[0] == '\0')
	{
		RefreshAllClients();
		return;
	}

	CCSPlayerController controller = CCSPlayerController.FromSteamId(steamId);
	if (controller != NULL_ENTITY && controller.IsValid())
	{
		int s = controller.GetSlot();
		if (IsValidSlotIndex(s))
			RefreshClient(s);
	}
}

public Source2ModAction Hook_ClientPutInServer(ClientPutInServerContext ctx, bool post)
{
	int s = ctx.slot.Get();
	if (IsValidSlotIndex(s))
	{
		g_ClientState[s].clanModified = false;
		g_ClientState[s].origClanPtr = view_as<SchemaObject>(0);
		Source2ModScheduler.NextFrame(Task_RefreshSlot, s);
	}
	return Action_Ignore;
}

public Source2ModAction Hook_ClientDisconnect(ClientDisconnectContext ctx, bool post)
{
	int s = ctx.slot.Get();
	if (IsValidSlotIndex(s))
	{
		RestoreClientClanPointer(s);
		ResetClientState(s);
	}
	return Action_Ignore;
}

public Source2ModAction Hook_ClientSettingsChanged(ClientSlotContext ctx, bool post)
{
	if (!g_bProtectScoreTag)
		return Action_Ignore;

	int s = ctx.slot.Get();
	if (IsValidSlotIndex(s))
	{
		Source2ModScheduler.NextFrame(Task_ApplyScoreTagOnly, s);
	}
	return Action_Ignore;
}

public Source2ModAction Event_PlayerRefresh(IGameEvent event, bool post, bool &dontBroadcast)
{
	int userId = event.GetInt("userid");
	CCSPlayerController controller = CCSPlayerController.FromUserId(userId);
	if (controller == NULL_ENTITY || !controller.IsValid())
		return Action_Ignore;

	int s = controller.GetSlot();
	if (IsValidSlotIndex(s))
	{
		Source2ModScheduler.NextFrame(Task_RefreshSlot, s);
	}
	return Action_Ignore;
}

public Source2ModAction Event_RoundStart(IGameEvent event, bool post, bool &dontBroadcast)
{
	Source2ModScheduler.NextFrame(Task_RefreshAll, 0);
	return Action_Ignore;
}

public void Task_RefreshSlot(any data)
{
	int s = view_as<int>(data);
	if (IsValidSlotIndex(s))
	{
		RefreshClient(s);
	}
}

public void Task_ApplyScoreTagOnly(any data)
{
	int s = view_as<int>(data);
	if (IsValidSlotIndex(s))
	{
		ApplyScoreTag(s);
	}
}

public void Task_RefreshAll(any data)
{
	RefreshAllClients();
}

public void Cmd_ReloadTags(Source2ModCommandContext context, Source2ModCommandArgs args, bool post)
{
	if (LoadTagsConfig())
	{
		RefreshAllClients();
		Source2ModCommands.ReplyToCommand(context, "[s2m_tags] Config basariyla yenilendi ve tum oyuncular guncellendi.");
	}
	else
	{
		Source2ModCommands.ReplyToCommand(context, "[s2m_tags] Config yenilenemedi! Sunucu konsolunu kontrol edin.");
	}
}

// ============================================================================
// UM_SayText2 Chat Formatting
// ============================================================================

public Source2ModAction OnSayText2(int clients[2], int messageId, NetMessage msg)
{
	int entityIndex = Source2ModNetworkMessages.GetInt32(msg, "entityindex");
	if (entityIndex <= 0 || entityIndex > GetActiveMaxSlots())
		return Action_Ignore;

	char msgName[64];
	Source2ModNetworkMessages.GetString(msg, "messagename", msgName, sizeof(msgName));

	// Only intercept standard CS2 player chat messages; leave AdminChat/system messages untouched
	if (Source2ModUtils.Find(msgName, "Cstrike_Chat_") != 0)
		return Action_Ignore;

	int slot = entityIndex - 1;
	if (!IsValidSlotIndex(slot))
		return Action_Ignore;

	CCSPlayerController controller = CCSPlayerController.FromSlot(CPlayerSlot(slot));
	if (controller == NULL_ENTITY || !controller.IsValid())
		return Action_Ignore;

	if (!g_bApplyToBots && controller.IsBot())
		return Action_Ignore;

	ResolveClientTag(slot, controller);

	char rawName[128];
	char rawMessage[512];
	Source2ModNetworkMessages.GetString(msg, "param1", rawName, sizeof(rawName));
	Source2ModNetworkMessages.GetString(msg, "param2", rawMessage, sizeof(rawMessage));

	// Sanitize player-controlled text to prevent color/control byte spoofing
	SanitizeControlBytes(rawName);
	SanitizeControlBytes(rawMessage);

	bool isAllChat = (Source2ModUtils.Find(msgName, "Cstrike_Chat_All") == 0);
	bool isDead = (Source2ModUtils.Find(msgName, "Dead") != -1);
	bool isSpec = (Source2ModUtils.Find(msgName, "Spec") != -1);

	int team = controller.m_iTeamNum;
	char deadPrefix[64];
	if (isDead)
		Source2ModUtils.Copy(deadPrefix, sizeof(deadPrefix), g_szPrefixDead);
	else
		deadPrefix[0] = '\0';

	char teamPrefix[64];
	if (isSpec || team == TEAM_SPEC)
		Source2ModUtils.Copy(teamPrefix, sizeof(teamPrefix), g_szPrefixTeamSpec);
	else if (team == TEAM_T)
		Source2ModUtils.Copy(teamPrefix, sizeof(teamPrefix), g_szPrefixTeamT);
	else if (team == TEAM_CT)
		Source2ModUtils.Copy(teamPrefix, sizeof(teamPrefix), g_szPrefixTeamCT);
	else
		Source2ModUtils.Copy(teamPrefix, sizeof(teamPrefix), g_szPrefixTeamNone);

	// Select chat format template
	char templateStr[MAX_FORMAT_LEN];
	Source2ModUtils.Copy(templateStr, sizeof(templateStr), isAllChat ? g_szFormatAllChat : g_szFormatTeamChat);

	// Expand structural chat tokens in formatted template (keep name & message as %s1/%s2 in messagename
	// so CS2 Panorama renders color bytes in messagename while player-controlled strings stay safely in param1/param2)
	char formatted[640];
	Source2ModUtils.Copy(formatted, sizeof(formatted), templateStr);

	char nameMarker[] = "\x1F__S2M_NAME__\x1F";
	char msgMarker[] = "\x1F__S2M_MSG__\x1F";
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{dead}", deadPrefix);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{team_prefix}", teamPrefix);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{tag}", g_ClientState[slot].resolvedChatTag);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{name_color}", g_ClientState[slot].resolvedNameColor);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{chat_color}", g_ClientState[slot].resolvedChatColor);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{name}", nameMarker);
	Source2ModUtils.Replace(formatted, sizeof(formatted), "{message}", msgMarker);

	// Expand built-in & custom placeholders
	ExpandPlaceholders(slot, controller, formatted, sizeof(formatted));

	// Translate color tokens to CS2 chat color bytes
	TranslateColorTokens(formatted, sizeof(formatted));

	// Ensure leading printable space for CS2 color code rendering
	if (formatted[0] != '\0' && formatted[0] >= 1 && formatted[0] <= 16)
	{
		char padded[640];
		Source2ModApi.Format(padded, sizeof(padded), " %s", formatted);
		Source2ModUtils.Copy(formatted, sizeof(formatted), padded);
	}

	bool hasName = (Source2ModUtils.Find(formatted, nameMarker) != -1);
	bool hasMessage = (Source2ModUtils.Find(formatted, msgMarker) != -1);
	Source2ModUtils.Replace(formatted, sizeof(formatted), nameMarker, "%s1");
	Source2ModUtils.Replace(formatted, sizeof(formatted), msgMarker, "%s2");

	Source2ModNetworkMessages.SetString(msg, "messagename", formatted);
	Source2ModNetworkMessages.SetString(msg, "param1", hasName ? rawName : "");
	Source2ModNetworkMessages.SetString(msg, "param2", hasMessage ? rawMessage : "");
	Source2ModNetworkMessages.SetString(msg, "param3", "");
	Source2ModNetworkMessages.SetString(msg, "param4", "");

	return Action_Override;
}

// ============================================================================
// Tag Resolution & Scoreboard Application
// ============================================================================

void RefreshAllClients()
{
	int maxSlots = GetActiveMaxSlots();
	for (int i = 0; i < maxSlots; i++)
	{
		RefreshClient(i);
	}
}

void RefreshClient(int slot)
{
	if (!IsValidSlotIndex(slot))
		return;

	CCSPlayerController controller = CCSPlayerController.FromSlot(CPlayerSlot(slot));
	if (controller == NULL_ENTITY || !controller.IsValid())
		return;

	if (!g_bApplyToBots && controller.IsBot())
		return;

	ResolveClientTag(slot, controller);
	ApplyScoreTag(slot);
}

void ResolveClientTag(int slot, CCSPlayerController controller)
{
	TagRule primary;
	primary = g_DefaultRule;

	char steamId[32];
	steamId[0] = '\0';
	if (!controller.IsBot())
	{
		controller.GetSteamID(steamId, sizeof(steamId));
	}

	bool foundPrimary = false;

	// 1. SteamID64 override in config (highest config priority)
	if (steamId[0] != '\0' && !Source2ModUtils.Equal(steamId, "0") && g_hSteamIdRules != null)
	{
		TagRule steamRule;
		if (g_hSteamIdRules.GetArray(steamId, steamRule, sizeof(TagRule)))
		{
			primary = steamRule;
			foundPrimary = true;
		}
	}

	// 2. Permission rules in JSON order (append: false for primary, append: true for badges)
	char appendedChatTags[MAX_TAG_LEN];
	appendedChatTags[0] = '\0';
	char fallbackScoreTag[MAX_TAG_LEN];
	fallbackScoreTag[0] = '\0';
	char fallbackNameColor[MAX_COLOR_LEN];
	fallbackNameColor[0] = '\0';
	char fallbackChatColor[MAX_COLOR_LEN];
	fallbackChatColor[0] = '\0';

	if (g_hPermRules != null && !controller.IsBot())
	{
		CPlayerSlot pSlot = CPlayerSlot(slot);
		int count = g_hPermRules.Length;
		for (int i = 0; i < count; i++)
		{
			TagRule rule;
			g_hPermRules.GetArray(i, rule, sizeof(TagRule));

			if (rule.permission[0] == '\0')
				continue;

			if (!Source2ModPermissions.PlayerHasPermission(pSlot, rule.permission))
				continue;

			if (!rule.append)
			{
				if (!foundPrimary)
				{
					primary = rule;
					foundPrimary = true;
				}
			}
			else
			{
				if (rule.chatTag[0] != '\0')
				{
					AppendBadgeText(appendedChatTags, sizeof(appendedChatTags), rule.chatTag);
				}
				if (fallbackScoreTag[0] == '\0' && rule.scoreTag[0] != '\0')
				{
					Source2ModUtils.Copy(fallbackScoreTag, sizeof(fallbackScoreTag), rule.scoreTag);
				}
				if (fallbackNameColor[0] == '\0' && rule.nameColor[0] != '\0')
				{
					Source2ModUtils.Copy(fallbackNameColor, sizeof(fallbackNameColor), rule.nameColor);
				}
				if (fallbackChatColor[0] == '\0' && rule.chatColor[0] != '\0')
				{
					Source2ModUtils.Copy(fallbackChatColor, sizeof(fallbackChatColor), rule.chatColor);
				}
			}
		}
	}

	// If player only matched append:true rules (no primary SteamID/perm rule), let append rule fill empty score/colors
	if (!foundPrimary)
	{
		if (primary.scoreTag[0] == '\0' && fallbackScoreTag[0] != '\0')
			Source2ModUtils.Copy(primary.scoreTag, sizeof(primary.scoreTag), fallbackScoreTag);
		if (fallbackNameColor[0] != '\0')
			Source2ModUtils.Copy(primary.nameColor, sizeof(primary.nameColor), fallbackNameColor);
		if (fallbackChatColor[0] != '\0')
			Source2ModUtils.Copy(primary.chatColor, sizeof(primary.chatColor), fallbackChatColor);
	}

	// Build final chat tag: primary + config append badges + native extra badges
	char finalChatTag[MAX_TAG_LEN];
	Source2ModUtils.Copy(finalChatTag, sizeof(finalChatTag), primary.chatTag);

	if (appendedChatTags[0] != '\0')
	{
		AppendTagSection(finalChatTag, sizeof(finalChatTag), appendedChatTags);
	}

	if (g_ClientBadgeKeys[slot] != null && g_ClientBadges[slot] != null)
	{
		int badgeCount = g_ClientBadgeKeys[slot].Length;
		for (int i = 0; i < badgeCount; i++)
		{
			char key[64];
			char badge[MAX_TAG_LEN];
			g_ClientBadgeKeys[slot].GetString(i, key, sizeof(key));
			if (g_ClientBadges[slot].GetString(key, badge, sizeof(badge)) && badge[0] != '\0')
			{
				AppendTagSection(finalChatTag, sizeof(finalChatTag), badge);
			}
		}
	}

	// Ensure trailing space when tag is non-empty so tag doesn't glue to player name
	int tagLen = Source2ModUtils.Length(finalChatTag);
	if (tagLen > 0 && finalChatTag[tagLen - 1] != ' ')
	{
		AppendString(finalChatTag, sizeof(finalChatTag), " ");
	}

	Source2ModUtils.Copy(g_ClientState[slot].resolvedScoreTag, sizeof(g_ClientState[].resolvedScoreTag), primary.scoreTag);
	Source2ModUtils.Copy(g_ClientState[slot].resolvedChatTag, sizeof(g_ClientState[].resolvedChatTag), finalChatTag);
	Source2ModUtils.Copy(g_ClientState[slot].resolvedNameColor, sizeof(g_ClientState[].resolvedNameColor), primary.nameColor);
	Source2ModUtils.Copy(g_ClientState[slot].resolvedChatColor, sizeof(g_ClientState[].resolvedChatColor), primary.chatColor);

	// 3. Apply per-client Native overrides if present
	if (g_ClientState[slot].hasOverride)
	{
		if (g_ClientState[slot].overrideScoreTag[0] != '\0')
			Source2ModUtils.Copy(g_ClientState[slot].resolvedScoreTag, sizeof(g_ClientState[].resolvedScoreTag), g_ClientState[slot].overrideScoreTag);
		if (g_ClientState[slot].overrideChatTag[0] != '\0')
			Source2ModUtils.Copy(g_ClientState[slot].resolvedChatTag, sizeof(g_ClientState[].resolvedChatTag), g_ClientState[slot].overrideChatTag);
		if (g_ClientState[slot].overrideNameColor[0] != '\0')
			Source2ModUtils.Copy(g_ClientState[slot].resolvedNameColor, sizeof(g_ClientState[].resolvedNameColor), g_ClientState[slot].overrideNameColor);
		if (g_ClientState[slot].overrideChatColor[0] != '\0')
			Source2ModUtils.Copy(g_ClientState[slot].resolvedChatColor, sizeof(g_ClientState[].resolvedChatColor), g_ClientState[slot].overrideChatColor);
	}
}

void ApplyScoreTag(int slot)
{
	if (g_iClanOffset < 0 || !IsValidSlotIndex(slot) || g_ClanMem[slot] == null)
		return;

	CCSPlayerController controller = CCSPlayerController.FromSlot(CPlayerSlot(slot));
	if (controller == NULL_ENTITY || !controller.IsValid())
		return;

	if (!g_bApplyToBots && controller.IsBot())
		return;

	// If resolved score_tag is empty, leave the player's own Steam clan tag untouched
	if (g_ClientState[slot].resolvedScoreTag[0] == '\0')
	{
		if (g_ClientState[slot].clanModified)
		{
			RestoreClientClanPointer(slot);
		}
		return;
	}

	char expanded[MAX_TAG_LEN];
	char trimmed[MAX_TAG_LEN];
	Source2ModUtils.Copy(expanded, sizeof(expanded), g_ClientState[slot].resolvedScoreTag);
	ExpandPlaceholders(slot, controller, expanded, sizeof(expanded));
	StripColorTokens(expanded, sizeof(expanded));
	SanitizeControlBytes(expanded);
	Source2ModUtils.Trim(expanded, trimmed, sizeof(trimmed));

	// CS2 scoreboard automatically wraps m_szClan in [...], so strip one pair of outer brackets if configured
	int trimmedLen = Source2ModUtils.Length(trimmed);
	if (trimmedLen >= 2 && trimmed[0] == '[' && trimmed[trimmedLen - 1] == ']')
	{
		trimmed[trimmedLen - 1] = '\0';
		char unbracketed[MAX_TAG_LEN];
		Source2ModUtils.Copy(unbracketed, sizeof(unbracketed), trimmed[1]);
		Source2ModUtils.Copy(trimmed, sizeof(trimmed), unbracketed);
	}

	// Truncate cleanly for scoreboard display
	if (Source2ModUtils.Length(trimmed) > MAX_CLAN_STR_LEN)
	{
		trimmed[MAX_CLAN_STR_LEN] = '\0';
	}

	if (!g_ClientState[slot].clanModified)
	{
		g_ClientState[slot].origClanPtr = Source2ModSchema.GetObjectAt(controller, g_iClanOffset);
		g_ClientState[slot].clanModified = true;
	}

	Source2ModSchema.SetStringAt(g_ClanMem[slot].Address, 0, trimmed, MAX_CLAN_MEM_BYTES);
	Source2ModSchema.SetObjectAt(controller, g_iClanOffset, g_ClanMem[slot].Address);
	Source2ModSchema.StateChanged(controller, "CCSPlayerController", "m_szClan");
}

void RestoreClientClanPointer(int slot)
{
	if (g_iClanOffset < 0 || !IsValidSlotIndex(slot) || !g_ClientState[slot].clanModified)
		return;

	CCSPlayerController controller = CCSPlayerController.FromSlot(CPlayerSlot(slot));
	if (controller != NULL_ENTITY && controller.IsValid())
	{
		SchemaObject currentPtr = Source2ModSchema.GetObjectAt(controller, g_iClanOffset);
		if (g_ClanMem[slot] != null && currentPtr == g_ClanMem[slot].Address)
		{
			Source2ModSchema.SetObjectAt(controller, g_iClanOffset, g_ClientState[slot].origClanPtr);
			Source2ModSchema.StateChanged(controller, "CCSPlayerController", "m_szClan");
		}
	}

	g_ClientState[slot].clanModified = false;
	g_ClientState[slot].origClanPtr = view_as<SchemaObject>(0);
}

// ============================================================================
// Placeholder & Color Processing
// ============================================================================

void ExpandPlaceholders(int slot, CCSPlayerController controller, char[] buffer, int maxlen)
{
	if (Source2ModUtils.Find(buffer, "{") == -1)
		return;

	char val[64];

	if (Source2ModUtils.Find(buffer, "{userid}") != -1)
	{
		Source2ModUtils.IntToString(controller.GetUserID(), val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{userid}", val);
	}
	if (Source2ModUtils.Find(buffer, "{id}") != -1 || Source2ModUtils.Find(buffer, "{index}") != -1)
	{
		Source2ModUtils.IntToString(slot + 1, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{id}", val);
		Source2ModUtils.Replace(buffer, maxlen, "{index}", val);
	}
	if (Source2ModUtils.Find(buffer, "{slot}") != -1)
	{
		Source2ModUtils.IntToString(slot, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{slot}", val);
	}
	if (Source2ModUtils.Find(buffer, "{steamid}") != -1)
	{
		controller.GetSteamID(val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{steamid}", val);
	}
	if (Source2ModUtils.Find(buffer, "{team_name}") != -1)
	{
		int team = controller.m_iTeamNum;
		if (team == TEAM_T)
			Source2ModUtils.Replace(buffer, maxlen, "{team_name}", g_szTeamNameT);
		else if (team == TEAM_CT)
			Source2ModUtils.Replace(buffer, maxlen, "{team_name}", g_szTeamNameCT);
		else if (team == TEAM_SPEC)
			Source2ModUtils.Replace(buffer, maxlen, "{team_name}", g_szTeamNameSpec);
		else
			Source2ModUtils.Replace(buffer, maxlen, "{team_name}", g_szTeamNameNone);
	}
	if (Source2ModUtils.Find(buffer, "{ping}") != -1)
	{
		Source2ModUtils.IntToString(controller.m_iPing, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{ping}", val);
	}
	if (Source2ModUtils.Find(buffer, "{hp}") != -1)
	{
		int hp = controller.m_bPawnIsAlive ? controller.GetHealth() : 0;
		Source2ModUtils.IntToString(hp, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{hp}", val);
	}
	if (Source2ModUtils.Find(buffer, "{money}") != -1)
	{
		int money = 0;
		CCSPlayerController_InGameMoneyServices moneySvc = controller.m_pInGameMoneyServices;
		if (!moneySvc.IsNull)
			money = moneySvc.m_iAccount;
		Source2ModUtils.IntToString(money, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{money}", val);
	}
	if (Source2ModUtils.Find(buffer, "{score}") != -1)
	{
		Source2ModUtils.IntToString(controller.m_iScore, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{score}", val);
	}
	if (Source2ModUtils.Find(buffer, "{mvps}") != -1)
	{
		Source2ModUtils.IntToString(controller.m_iMVPs, val, sizeof(val));
		Source2ModUtils.Replace(buffer, maxlen, "{mvps}", val);
	}
	if (Source2ModUtils.Find(buffer, "{kills}") != -1 || Source2ModUtils.Find(buffer, "{deaths}") != -1 || Source2ModUtils.Find(buffer, "{assists}") != -1)
	{
		int kills = 0, deaths = 0, assists = 0;
		CCSPlayerController_ActionTrackingServices trackSvc = controller.m_pActionTrackingServices;
		if (!trackSvc.IsNull)
		{
			CSMatchStats_t stats = trackSvc.m_matchStats;
			if (!stats.IsNull)
			{
				kills = stats.m_iKills;
				deaths = stats.m_iDeaths;
				assists = stats.m_iAssists;
			}
		}

		if (Source2ModUtils.Find(buffer, "{kills}") != -1)
		{
			Source2ModUtils.IntToString(kills, val, sizeof(val));
			Source2ModUtils.Replace(buffer, maxlen, "{kills}", val);
		}
		if (Source2ModUtils.Find(buffer, "{deaths}") != -1)
		{
			Source2ModUtils.IntToString(deaths, val, sizeof(val));
			Source2ModUtils.Replace(buffer, maxlen, "{deaths}", val);
		}
		if (Source2ModUtils.Find(buffer, "{assists}") != -1)
		{
			Source2ModUtils.IntToString(assists, val, sizeof(val));
			Source2ModUtils.Replace(buffer, maxlen, "{assists}", val);
		}
	}

	// Custom per-player placeholders registered via Tags_SetPlaceholder
	if (g_ClientPlaceholderKeys[slot] != null && g_ClientPlaceholders[slot] != null)
	{
		int count = g_ClientPlaceholderKeys[slot].Length;
		for (int i = 0; i < count; i++)
		{
			char key[64];
			char token[72];
			char replacement[128];
			g_ClientPlaceholderKeys[slot].GetString(i, key, sizeof(key));
			Source2ModApi.Format(token, sizeof(token), "{%s}", key);
			if (Source2ModUtils.Find(buffer, token) != -1 && g_ClientPlaceholders[slot].GetString(key, replacement, sizeof(replacement)))
			{
				Source2ModUtils.Replace(buffer, maxlen, token, replacement);
			}
		}
	}
}

void TranslateColorTokens(char[] buffer, int maxlen)
{
	if (Source2ModUtils.Find(buffer, "{") == -1)
		return;

	for (int i = 0; i < sizeof(g_szColorTokens); i++)
	{
		if (Source2ModUtils.Find(buffer, g_szColorTokens[i], false) != -1)
		{
			Source2ModUtils.Replace(buffer, maxlen, g_szColorTokens[i], g_szColorBytes[i], false);
		}
	}
}

void StripColorTokens(char[] buffer, int maxlen)
{
	if (Source2ModUtils.Find(buffer, "{") == -1)
		return;

	for (int i = 0; i < sizeof(g_szColorTokens); i++)
	{
		if (Source2ModUtils.Find(buffer, g_szColorTokens[i], false) != -1)
		{
			Source2ModUtils.Replace(buffer, maxlen, g_szColorTokens[i], "", false);
		}
	}
}

void SanitizeControlBytes(char[] buffer)
{
	int readIdx = 0;
	int writeIdx = 0;
	while (buffer[readIdx] != '\0')
	{
		int c = buffer[readIdx] & 0xFF;
		if (c >= 0x20 || c == '\t')
		{
			buffer[writeIdx++] = buffer[readIdx];
		}
		readIdx++;
	}
	buffer[writeIdx] = '\0';
}

// ============================================================================
// JSON Config Loading
// ============================================================================

bool LoadTagsConfig()
{
	char configDir[PLATFORM_MAX_PATH];
	char configPath[PLATFORM_MAX_PATH];
	Source2ModPaths.PluginConfigDirectory(configDir, sizeof(configDir));
	Source2ModApi.Format(configPath, sizeof(configPath), "%s/tags.json", configDir);

	if (!Source2ModFiles.FileExists(configPath))
	{
		WriteDefaultConfig(configDir, configPath);
	}

	char rawJson[MAX_CONFIG_BYTES];
	int bytesRead = Source2ModFiles.ReadFile(configPath, rawJson, sizeof(rawJson));
	if (bytesRead <= 0)
	{
		Source2ModApi.LogError("Failed to read config file: %s", configPath);
		return false;
	}

	ISource2ModJSONDocument doc = Source2ModJSON.Parse(rawJson, bytesRead);
	if (doc == null || !doc.IsValid())
	{
		char err[256];
		if (doc != null)
		{
			doc.GetError(err, sizeof(err));
			delete doc;
		}
		else
		{
			Source2ModUtils.Copy(err, sizeof(err), "unknown parse error");
		}
		Source2ModApi.LogError("Invalid JSON in %s: %s", configPath, err);
		return false;
	}

	ISource2ModJSONValue root = doc.Root();
	if (root == null || !root.IsObject())
	{
		Source2ModApi.LogError("Root JSON value must be an object in %s", configPath);
		delete doc;
		return false;
	}

	// Reset rules
	g_hPermRules.Clear();
	g_hSteamIdRules.Clear();
	ResetDefaultRule();

	// settings
	ISource2ModJSONValue settings = root.Get("settings");
	if (settings != null && settings.IsObject())
	{
		g_bProtectScoreTag = settings.GetBool("protect_score_tag", true);
		g_bApplyToBots = settings.GetBool("apply_to_bots", false);
		settings.GetString("badge_separator", g_szBadgeSeparator, sizeof(g_szBadgeSeparator), " ");
	}

	// prefixes
	ISource2ModJSONValue prefixes = root.Get("prefixes");
	if (prefixes != null && prefixes.IsObject())
	{
		prefixes.GetString("dead", g_szPrefixDead, sizeof(g_szPrefixDead), "{grey}*ÖLÜ* ");
		prefixes.GetString("team_t", g_szPrefixTeamT, sizeof(g_szPrefixTeamT), "{gold}(T) ");
		prefixes.GetString("team_ct", g_szPrefixTeamCT, sizeof(g_szPrefixTeamCT), "{lightblue}(CT) ");
		prefixes.GetString("team_spec", g_szPrefixTeamSpec, sizeof(g_szPrefixTeamSpec), "{grey}(İzleyici) ");
		prefixes.GetString("team_none", g_szPrefixTeamNone, sizeof(g_szPrefixTeamNone), "");
	}

	// team_names
	ISource2ModJSONValue teamNames = root.Get("team_names");
	if (teamNames != null && teamNames.IsObject())
	{
		teamNames.GetString("t", g_szTeamNameT, sizeof(g_szTeamNameT), "T");
		teamNames.GetString("ct", g_szTeamNameCT, sizeof(g_szTeamNameCT), "CT");
		teamNames.GetString("spec", g_szTeamNameSpec, sizeof(g_szTeamNameSpec), "SPEC");
		teamNames.GetString("none", g_szTeamNameNone, sizeof(g_szTeamNameNone), "");
	}

	// formats
	ISource2ModJSONValue formats = root.Get("formats");
	if (formats != null && formats.IsObject())
	{
		formats.GetString("all_chat", g_szFormatAllChat, sizeof(g_szFormatAllChat), " {dead}{tag}{name_color}{name}{default}: {chat_color}{message}");
		formats.GetString("team_chat", g_szFormatTeamChat, sizeof(g_szFormatTeamChat), " {dead}{team_prefix}{tag}{name_color}{name}{default}: {chat_color}{message}");
	}

	// default rule
	ISource2ModJSONValue defObj = root.Get("default");
	if (defObj != null && defObj.IsObject())
	{
		ParseTagRule(defObj, g_DefaultRule, true);
	}

	// permissions array (ordered)
	ISource2ModJSONValue perms = root.Get("permissions");
	if (perms != null && perms.IsArray())
	{
		int count = perms.Count();
		for (int i = 0; i < count; i++)
		{
			ISource2ModJSONValue item = perms.At(i);
			if (item == null || !item.IsObject())
				continue;

			TagRule rule;
			ParseTagRule(item, rule, false);
			if (rule.permission[0] != '\0')
			{
				g_hPermRules.PushArray(rule, sizeof(TagRule));
			}
		}
	}

	// steamids object
	ISource2ModJSONValue steamIds = root.Get("steamids");
	if (steamIds != null && steamIds.IsObject())
	{
		int count = steamIds.Count();
		for (int i = 0; i < count; i++)
		{
			char key[32];
			steamIds.KeyAt(i, key, sizeof(key));
			ISource2ModJSONValue val = steamIds.At(i);
			if (key[0] == '\0' || val == null || !val.IsObject())
				continue;

			TagRule rule;
			ParseTagRule(val, rule, false);
			g_hSteamIdRules.SetArray(key, rule, sizeof(TagRule));
		}
	}

	delete doc;
	Source2ModApi.Log("Loaded config (%d permission rules, %d SteamID rules) from %s",
		g_hPermRules.Length, g_hSteamIdRules.Size, configPath);
	return true;
}

void ParseTagRule(ISource2ModJSONValue obj, TagRule rule, bool isDefault)
{
	obj.GetString("permission", rule.permission, sizeof(rule.permission), "");
	rule.append = obj.GetBool("append", false);
	obj.GetString("score_tag", rule.scoreTag, sizeof(rule.scoreTag), "");
	obj.GetString("chat_tag", rule.chatTag, sizeof(rule.chatTag), "");

	if (isDefault)
	{
		obj.GetString("name_color", rule.nameColor, sizeof(rule.nameColor), "{team}");
		obj.GetString("chat_color", rule.chatColor, sizeof(rule.chatColor), "{default}");
	}
	else if (rule.append)
	{
		obj.GetString("name_color", rule.nameColor, sizeof(rule.nameColor), "");
		obj.GetString("chat_color", rule.chatColor, sizeof(rule.chatColor), "");
	}
	else
	{
		obj.GetString("name_color", rule.nameColor, sizeof(rule.nameColor), g_DefaultRule.nameColor);
		obj.GetString("chat_color", rule.chatColor, sizeof(rule.chatColor), g_DefaultRule.chatColor);
	}
}

void ResetDefaultRule()
{
	g_DefaultRule.permission[0] = '\0';
	g_DefaultRule.append = false;
	g_DefaultRule.scoreTag[0] = '\0';
	Source2ModUtils.Copy(g_DefaultRule.chatTag, sizeof(g_DefaultRule.chatTag), "{grey}[#{userid}] ");
	Source2ModUtils.Copy(g_DefaultRule.nameColor, sizeof(g_DefaultRule.nameColor), "{team}");
	Source2ModUtils.Copy(g_DefaultRule.chatColor, sizeof(g_DefaultRule.chatColor), "{default}");
}

void WriteDefaultConfig(const char[] configDir, const char[] configPath)
{
	Source2ModFiles.CreateDirectory(configDir);

	Source2ModFile file = Source2ModFile.Open(configPath, "w");
	if (file == null)
	{
		Source2ModApi.LogError("Could not create default config at %s", configPath);
		return;
	}

	file.WriteLine("{");
	file.WriteLine("  \"settings\": {");
	file.WriteLine("    \"protect_score_tag\": true,");
	file.WriteLine("    \"apply_to_bots\": false,");
	file.WriteLine("    \"badge_separator\": \" \"");
	file.WriteLine("  },");
	file.WriteLine("  \"prefixes\": {");
	file.WriteLine("    \"dead\": \"{grey}*ÖLÜ* \",");
	file.WriteLine("    \"team_t\": \"{gold}(T) \",");
	file.WriteLine("    \"team_ct\": \"{lightblue}(CT) \",");
	file.WriteLine("    \"team_spec\": \"{grey}(İzleyici) \",");
	file.WriteLine("    \"team_none\": \"\"");
	file.WriteLine("  },");
	file.WriteLine("  \"team_names\": {");
	file.WriteLine("    \"t\": \"T\",");
	file.WriteLine("    \"ct\": \"CT\",");
	file.WriteLine("    \"spec\": \"SPEC\",");
	file.WriteLine("    \"none\": \"\"");
	file.WriteLine("  },");
	file.WriteLine("  \"formats\": {");
	file.WriteLine("    \"all_chat\": \" {dead}{tag}{name_color}{name}{default}: {chat_color}{message}\",");
	file.WriteLine("    \"team_chat\": \" {dead}{team_prefix}{tag}{name_color}{name}{default}: {chat_color}{message}\"");
	file.WriteLine("  },");
	file.WriteLine("  \"default\": {");
	file.WriteLine("    \"score_tag\": \"\",");
	file.WriteLine("    \"chat_tag\": \"{grey}[#{userid}] \",");
	file.WriteLine("    \"name_color\": \"{team}\",");
	file.WriteLine("    \"chat_color\": \"{default}\"");
	file.WriteLine("  },");
	file.WriteLine("  \"permissions\": [");
	file.WriteLine("    {");
	file.WriteLine("      \"permission\": \"admin.root\",");
	file.WriteLine("      \"append\": false,");
	file.WriteLine("      \"score_tag\": \"KURUCU\",");
	file.WriteLine("      \"chat_tag\": \"{red}[KURUCU] {grey}[#{userid}] \",");
	file.WriteLine("      \"name_color\": \"{lightred}\",");
	file.WriteLine("      \"chat_color\": \"{lime}\"");
	file.WriteLine("    },");
	file.WriteLine("    {");
	file.WriteLine("      \"permission\": \"admin.generic\",");
	file.WriteLine("      \"append\": false,");
	file.WriteLine("      \"score_tag\": \"ADMIN\",");
	file.WriteLine("      \"chat_tag\": \"{green}[ADMIN] {grey}[#{userid}] \",");
	file.WriteLine("      \"name_color\": \"{lightgreen}\",");
	file.WriteLine("      \"chat_color\": \"{default}\"");
	file.WriteLine("    },");
	file.WriteLine("    {");
	file.WriteLine("      \"permission\": \"vip.tag\",");
	file.WriteLine("      \"append\": true,");
	file.WriteLine("      \"score_tag\": \"VIP\",");
	file.WriteLine("      \"chat_tag\": \"{gold}[VIP]\",");
	file.WriteLine("      \"name_color\": \"{gold}\",");
	file.WriteLine("      \"chat_color\": \"{default}\"");
	file.WriteLine("    }");
	file.WriteLine("  ],");
	file.WriteLine("  \"steamids\": {}");
	file.WriteLine("}");
	delete file;

	Source2ModApi.Log("Created default config at %s", configPath);
}

// ============================================================================
// Helpers
// ============================================================================

void ResetClientState(int slot)
{
	g_ClientState[slot].hasOverride = false;
	g_ClientState[slot].overrideScoreTag[0] = '\0';
	g_ClientState[slot].overrideChatTag[0] = '\0';
	g_ClientState[slot].overrideNameColor[0] = '\0';
	g_ClientState[slot].overrideChatColor[0] = '\0';

	g_ClientState[slot].resolvedScoreTag[0] = '\0';
	g_ClientState[slot].resolvedChatTag[0] = '\0';
	g_ClientState[slot].resolvedNameColor[0] = '\0';
	g_ClientState[slot].resolvedChatColor[0] = '\0';

	g_ClientState[slot].clanModified = false;
	g_ClientState[slot].origClanPtr = view_as<SchemaObject>(0);

	if (g_ClientBadges[slot] != null)
		g_ClientBadges[slot].Clear();
	if (g_ClientBadgeKeys[slot] != null)
		g_ClientBadgeKeys[slot].Clear();
	if (g_ClientPlaceholders[slot] != null)
		g_ClientPlaceholders[slot].Clear();
	if (g_ClientPlaceholderKeys[slot] != null)
		g_ClientPlaceholderKeys[slot].Clear();
}

void AppendString(char[] dest, int maxlen, const char[] src)
{
	int len = Source2ModUtils.Length(dest);
	if (len >= maxlen - 1)
		return;
	Source2ModUtils.Copy(dest[len], maxlen - len, src);
}

void AppendBadgeText(char[] dest, int maxlen, const char[] badge)
{
	if (dest[0] != '\0' && g_szBadgeSeparator[0] != '\0')
	{
		AppendString(dest, maxlen, g_szBadgeSeparator);
	}
	AppendString(dest, maxlen, badge);
}

void AppendTagSection(char[] dest, int maxlen, const char[] extra)
{
	int len = Source2ModUtils.Length(dest);
	if (len > 0 && dest[len - 1] != ' ' && g_szBadgeSeparator[0] != '\0')
	{
		AppendString(dest, maxlen, g_szBadgeSeparator);
	}
	AppendString(dest, maxlen, extra);
}

int GetActiveMaxSlots()
{
	return (MaxClients > 0 && MaxClients <= MAX_SLOTS) ? MaxClients : MAX_SLOTS;
}

bool IsValidSlotIndex(int slot)
{
	return (slot >= 0 && slot < MAX_SLOTS);
}

// ============================================================================
// Native Implementations
// ============================================================================

public any Native_SetOverride(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	g_ClientState[s].hasOverride = true;
	Source2ModNatives.GetString(2, g_ClientState[s].overrideScoreTag, sizeof(g_ClientState[].overrideScoreTag));
	Source2ModNatives.GetString(3, g_ClientState[s].overrideChatTag, sizeof(g_ClientState[].overrideChatTag));
	Source2ModNatives.GetString(4, g_ClientState[s].overrideNameColor, sizeof(g_ClientState[].overrideNameColor));
	Source2ModNatives.GetString(5, g_ClientState[s].overrideChatColor, sizeof(g_ClientState[].overrideChatColor));

	RefreshClient(s);
	return true;
}

public any Native_ClearOverride(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	g_ClientState[s].hasOverride = false;
	g_ClientState[s].overrideScoreTag[0] = '\0';
	g_ClientState[s].overrideChatTag[0] = '\0';
	g_ClientState[s].overrideNameColor[0] = '\0';
	g_ClientState[s].overrideChatColor[0] = '\0';

	RefreshClient(s);
	return true;
}

public any Native_SetExtraBadge(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	char key[64];
	char badge[MAX_TAG_LEN];
	Source2ModNatives.GetString(2, key, sizeof(key));
	Source2ModNatives.GetString(3, badge, sizeof(badge));

	if (key[0] == '\0')
		return false;

	if (!g_ClientBadges[s].ContainsKey(key))
	{
		g_ClientBadgeKeys[s].PushString(key);
	}
	g_ClientBadges[s].SetString(key, badge);

	RefreshClient(s);
	return true;
}

public any Native_ClearExtraBadge(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	char key[64];
	Source2ModNatives.GetString(2, key, sizeof(key));
	if (key[0] == '\0' || !g_ClientBadges[s].Remove(key))
		return false;

	int idx = g_ClientBadgeKeys[s].FindString(key);
	if (idx != -1)
		g_ClientBadgeKeys[s].Erase(idx);

	RefreshClient(s);
	return true;
}

public any Native_SetPlaceholder(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	char key[64];
	char value[128];
	Source2ModNatives.GetString(2, key, sizeof(key));
	Source2ModNatives.GetString(3, value, sizeof(value));

	if (key[0] == '\0')
		return false;

	if (!g_ClientPlaceholders[s].ContainsKey(key))
	{
		g_ClientPlaceholderKeys[s].PushString(key);
	}
	g_ClientPlaceholders[s].SetString(key, value);

	ApplyScoreTag(s);
	return true;
}

public any Native_ClearPlaceholder(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	char key[64];
	Source2ModNatives.GetString(2, key, sizeof(key));
	if (key[0] == '\0' || !g_ClientPlaceholders[s].Remove(key))
		return false;

	int idx = g_ClientPlaceholderKeys[s].FindString(key);
	if (idx != -1)
		g_ClientPlaceholderKeys[s].Erase(idx);

	ApplyScoreTag(s);
	return true;
}

public any Native_GetScoreTag(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	int maxlen = Source2ModNatives.GetCell(3);
	if (!IsValidSlotIndex(s) || maxlen <= 0)
		return 0;

	char expanded[MAX_TAG_LEN];
	Source2ModUtils.Copy(expanded, sizeof(expanded), g_ClientState[s].resolvedScoreTag);

	CCSPlayerController controller = CCSPlayerController.FromSlot(slot);
	if (controller != NULL_ENTITY && controller.IsValid())
	{
		ExpandPlaceholders(s, controller, expanded, sizeof(expanded));
		StripColorTokens(expanded, sizeof(expanded));
		SanitizeControlBytes(expanded);
	}

	int bytes = 0;
	Source2ModNatives.SetString(2, expanded, maxlen, true, bytes);
	return bytes;
}

public any Native_GetChatTag(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	int maxlen = Source2ModNatives.GetCell(3);
	if (!IsValidSlotIndex(s) || maxlen <= 0)
		return 0;

	int bytes = 0;
	Source2ModNatives.SetString(2, g_ClientState[s].resolvedChatTag, maxlen, true, bytes);
	return bytes;
}

public any Native_RefreshClient(Handle plugin, int numParams)
{
	CPlayerSlot slot = view_as<CPlayerSlot>(Source2ModNatives.GetCell(1));
	int s = slot.Get();
	if (!IsValidSlotIndex(s))
		return false;

	RefreshClient(s);
	return true;
}

public any Native_ReloadConfig(Handle plugin, int numParams)
{
	bool ok = LoadTagsConfig();
	if (ok)
		RefreshAllClients();
	return ok;
}
