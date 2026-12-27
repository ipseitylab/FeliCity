#ifndef FELICITY_PLAYER_TEAM_H
#define FELICITY_PLAYER_TEAM_H
#define FEL_STRINGIFY_ID(x) #x
#define FEL_EXPAND_ID(x) FEL_STRINGIFY_ID(x)
#ifdef FELICITY_TEAM
// An unquoted, build-time Team ID. Never trust a value from a mutable plist.
static inline const char *fel_player_team(void) { return FEL_EXPAND_ID(FELICITY_TEAM); }
#endif
#ifdef FELICITY_LOCAL_ID_DIGEST
static inline const char *fel_local_id_digest(void) { return FEL_EXPAND_ID(FELICITY_LOCAL_ID_DIGEST); }
#endif
#undef FEL_EXPAND_ID
#undef FEL_STRINGIFY_ID
#endif
