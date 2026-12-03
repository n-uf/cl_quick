# Sourced (bash) by scripts/modules.sh and scripts/ui-guard.sh: where cl_quick's own UI module lives and what it is called.
# The module's name is this one variable, and its folder is Modules/<name>/. Internal modules are plain names (quick_ui; a
# chat module would be quick_chat), only a proto-library takes the cl_* form (cl_ui). A rename is this line, the folder's
# `git mv`, and the `import` lines in Sources/ and Checks/, nothing else.
ui_module_name="quick_ui"
ui_module_dir="Modules/$ui_module_name"
