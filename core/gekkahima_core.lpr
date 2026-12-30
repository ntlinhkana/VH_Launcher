library gekkahima_core;

{$mode objfpc}{$H+}

uses
  gh_core_api;

exports
  gh_core_abi_version,
  gh_core_version_string,
  gh_core_ping,
  gh_core_free_string,
  gh_core_init,
  gh_core_shutdown,
  gh_core_thread_attach,
  gh_core_thread_detach,
  gh_core_set_runtime_mode,
  gh_core_set_embedded_defaults,
  gh_core_is_portable,
  gh_core_storage_uses_sqlite,
  gh_core_validate_subpath,
  gh_core_get_games_json,
  gh_core_get_game_versions_json,
  gh_core_get_patch_history_json,
  gh_core_set_game_dir,
  gh_core_get_game_dir,
  gh_core_set_ui_state,
  gh_core_get_ui_state,
  gh_core_preview_patch_targets_json,
  gh_core_install_patch_json,
  gh_core_uninstall_patch_json,
  gh_core_run_game,
  gh_core_run_steam,
  gh_core_get_portable_update_info_json,
  gh_core_install_portable_update_json,
  gh_core_fetch_cover_file,
  gh_core_get_release_url;

begin
  IsMultiThread := True;
end.
