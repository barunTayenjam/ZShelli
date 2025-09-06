#!/usr/bin/env zsh
#
# AI Git helper (aic) - Main plugin loader
# ----------------------------------------------------------------------------

# Resolve plugin directory and load component files.
0=${(%):-%x}
AIC_DIR=${0:h}

# Source all the component files in the correct order.
# The files are sourced relative to the main plugin directory.
source "${AIC_DIR}/aic.plugin.d/config.zsh"
source "${AIC_DIR}/aic.plugin.d/ui.zsh"
source "${AIC_DIR}/aic.plugin.d/api.zsh"
source "${AIC_DIR}/aic.plugin.d/git.zsh"
source "${AIC_DIR}/aic.plugin.d/main.zsh"
