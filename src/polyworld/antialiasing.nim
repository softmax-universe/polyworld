## Selects the world antialiasing target for the active rendering backend.

when defined(useMetal4) or defined(useDirectX) or defined(useVulkan):
  import backends/passes/antialiasing
else:
  import backends/opengl/antialiasing

export antialiasing
