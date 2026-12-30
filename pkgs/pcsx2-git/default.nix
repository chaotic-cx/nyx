{
  prev,
  gitOverride,
  ...
}:

gitOverride {
  nyxKey = "pcsx2_git";
  prev = prev.pcsx2;

  manifestPath = "pkgs/pcsx2-git/manifest.json";
  fetcher = "fetchFromGitHub";
  fetcherData = {
    owner = "PCSX2";
    repo = "pcsx2";
  };
  ref = "master";

  postOverride =
    old:
    let
      gitTag =
        if old.src ? rev then "git-${prev.lib.substring 0 7 old.src.rev}" else "git-${old.version}";
    in
    {
      postPatch = ''
        substituteInPlace cmake/Pcsx2Utils.cmake \
          --replace-fail 'set(PCSX2_GIT_TAG "")' 'set(PCSX2_GIT_TAG "${gitTag}")'

        # shaderc 2026.1 lacks nonsemantic_debug_source in its header and shared library.
        substituteInPlace pcsx2/GS/Renderers/Vulkan/VKShaderCache.cpp \
          --replace-fail $'\tX(shaderc_compile_options_set_generate_nonsemantic_debug_source) \\\n' "" \
          --replace-fail $'\t\tif (GSDeviceVK::GetInstance()->GetOptionalExtensions().vk_khr_shader_non_semantic_info)\n\t\t\tdyn_shaderc::shaderc_compile_options_set_generate_nonsemantic_debug_source(options);\n' ""
      '';

      buildInputs = old.buildInputs or [ ] ++ [ prev.rapidyaml ];
    };
}
