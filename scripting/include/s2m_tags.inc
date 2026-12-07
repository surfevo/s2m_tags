#if defined _s2m_tags_included
 #endinput
#endif
#define _s2m_tags_included

#include <source2mod/types>

/**
 * Sets a temporary tag override for a player.
 * Non-empty fields override the resolved JSON rule; pass "" to keep the rule's value.
 *
 * @param slot       Player slot (0-63).
 * @param scoreTag   Scoreboard clan tag override (supports placeholders).
 * @param chatTag    Chat tag override (supports color tokens & placeholders).
 * @param nameColor  Name color token override (e.g. "{red}", "{team}").
 * @param chatColor  Message color token override (e.g. "{default}", "{lime}").
 * @return           True on success, false if slot is invalid.
 */
native bool Tags_SetOverride(CPlayerSlot slot, const char[] scoreTag = "", const char[] chatTag = "", const char[] nameColor = "", const char[] chatColor = "");

/**
 * Clears any temporary tag override for a player and re-applies their config rule.
 *
 * @param slot  Player slot (0-63).
 * @return      True on success, false if slot is invalid.
 */
native bool Tags_ClearOverride(CPlayerSlot slot);

/**
 * Adds or updates a named extra chat badge appended after the player's primary chat tag.
 *
 * @param slot   Player slot (0-63).
 * @param key    Unique identifier for the badge (e.g. "rank", "vip_plugin").
 * @param badge  Badge text (supports color tokens & placeholders, e.g. "{gold}[MVP]").
 * @return       True on success, false if slot or key is invalid.
 */
native bool Tags_SetExtraBadge(CPlayerSlot slot, const char[] key, const char[] badge);

/**
 * Removes a named extra chat badge from a player.
 *
 * @param slot  Player slot (0-63).
 * @param key   Identifier previously passed to Tags_SetExtraBadge.
 * @return      True if removed, false otherwise.
 */
native bool Tags_ClearExtraBadge(CPlayerSlot slot, const char[] key);

/**
 * Registers or updates a custom per-player placeholder usable in score_tag, chat_tag,
 * and chat format templates.
 * Example: Tags_SetPlaceholder(slot, "rank", "Global") expands {rank} -> Global.
 *
 * @param slot   Player slot (0-63).
 * @param key    Placeholder name without braces (e.g. "rank", "level").
 * @param value  Replacement value (supports color tokens in chat; stripped for scoreboard).
 * @return       True on success, false if slot or key is invalid.
 */
native bool Tags_SetPlaceholder(CPlayerSlot slot, const char[] key, const char[] value);

/**
 * Removes a custom per-player placeholder.
 *
 * @param slot  Player slot (0-63).
 * @param key   Placeholder name without braces.
 * @return      True if removed, false otherwise.
 */
native bool Tags_ClearPlaceholder(CPlayerSlot slot, const char[] key);

/**
 * Gets the player's currently resolved scoreboard clan tag (with placeholders expanded).
 *
 * @param slot    Player slot (0-63).
 * @param buffer  Destination buffer.
 * @param maxlen  Maximum buffer size.
 * @return        Bytes written.
 */
native int Tags_GetScoreTag(CPlayerSlot slot, char[] buffer, int maxlen);

/**
 * Gets the player's currently resolved chat tag including appended badges (raw tokens).
 *
 * @param slot    Player slot (0-63).
 * @param buffer  Destination buffer.
 * @param maxlen  Maximum buffer size.
 * @return        Bytes written.
 */
native int Tags_GetChatTag(CPlayerSlot slot, char[] buffer, int maxlen);

/**
 * Re-evaluates the player's rules and re-applies their scoreboard tag immediately.
 *
 * @param slot  Player slot (0-63).
 * @return      True on success, false if slot is invalid.
 */
native bool Tags_RefreshClient(CPlayerSlot slot);

/**
 * Reloads tags.json from disk and refreshes all connected players.
 *
 * @return  True if the config loaded successfully.
 */
native bool Tags_ReloadConfig();

public SharedPlugin __pl_s2m_tags =
{
	name = "s2m_tags",
	file = "s2m_tags.smx",
#if defined REQUIRE_PLUGIN
	required = 1,
#else
	required = 0,
#endif
};

#if !defined REQUIRE_PLUGIN
public void __pl_s2m_tags_SetNTVOptional()
{
	MarkNativeAsOptional("Tags_SetOverride");
	MarkNativeAsOptional("Tags_ClearOverride");
	MarkNativeAsOptional("Tags_SetExtraBadge");
	MarkNativeAsOptional("Tags_ClearExtraBadge");
	MarkNativeAsOptional("Tags_SetPlaceholder");
	MarkNativeAsOptional("Tags_ClearPlaceholder");
	MarkNativeAsOptional("Tags_GetScoreTag");
	MarkNativeAsOptional("Tags_GetChatTag");
	MarkNativeAsOptional("Tags_RefreshClient");
	MarkNativeAsOptional("Tags_ReloadConfig");
}
#endif
