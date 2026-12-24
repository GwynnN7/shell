cmake_minimum_required(VERSION 3.19)

project(caelestia-shell LANGUAGES CXX)

include(GNUInstallDirs)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

set(ENABLE_MODULES "plugin;shell" CACHE STRING "Modules to build/install")
set(INSTALL_QMLDIR "${CMAKE_INSTALL_LIBDIR}/qt6/qml" CACHE STRING "QML install dir")
set(INSTALL_QSCONFDIR "${CMAKE_INSTALL_SYSCONFDIR}/xdg/quickshell/caelestia" CACHE STRING "Quickshell config install dir")

if("plugin" IN_LIST ENABLE_MODULES)
    add_subdirectory(plugin)
endif()

if("shell" IN_LIST ENABLE_MODULES)
    foreach(dir assets components daemons modules services utils)
        install(DIRECTORY ${dir} DESTINATION "${INSTALL_QSCONFDIR}")
    endforeach()

    # cmake never deletes, so a file the shell has dropped would stay installed, and QML still finds it: a
    # services/Colours.qml from before Colours moved into the plugin shadows the plugin's, and the shell comes up
    # with its colours undefined. scripts/prune-install.sh does this more thoroughly, but not every install runs it
    install(CODE "
        set(qsconf \"${INSTALL_QSCONFDIR}\")
        if(NOT IS_ABSOLUTE \"\${qsconf}\")
            set(qsconf \"\${CMAKE_INSTALL_PREFIX}/\${qsconf}\")
        endif()
        set(qsconf \"\$ENV{DESTDIR}\${qsconf}\")
        foreach(dir components daemons modules services utils)
            file(GLOB_RECURSE installed RELATIVE \"\${qsconf}\" \"\${qsconf}/\${dir}/*.qml\" \"\${qsconf}/\${dir}/*.js\")
            foreach(file IN LISTS installed)
                if(NOT EXISTS \"${CMAKE_CURRENT_SOURCE_DIR}/\${file}\")
                    message(STATUS \"Removing: \${qsconf}/\${file}\")
                    file(REMOVE \"\${qsconf}/\${file}\")
                endif()
            endforeach()
        endforeach()
    ")

    install(PROGRAMS assets/wrap_term_launch.sh DESTINATION "${INSTALL_QSCONFDIR}/assets")
    install(PROGRAMS assets/fetch-tile.sh DESTINATION "${INSTALL_QSCONFDIR}/assets")
    # Repaints the login screen from the shell's palette (daemons/LoginScreenSync.qml)
    install(PROGRAMS sddm/sync-sddm.sh DESTINATION "${INSTALL_QSCONFDIR}/sddm")
    # Runtime helpers spawned through Quickshell.shellPath (the process list,
    # the calendar's event reader, the Claude limits reader, and the system updater); the dev-only scripts beside them stay out of
    # the install
    install(PROGRAMS scripts/caelestia-process-monitor.py scripts/caelestia-calendar.py scripts/caelestia-claude-limits.py scripts/caelestia-updater.py scripts/caelestia-config.py scripts/caelestia-plugins.py DESTINATION "${INSTALL_QSCONFDIR}/scripts")

    # NOTE(fork): read when configuring, so make an edit to it re-run that on the next build; without
    # this a plain rebuild installed the shell.qml from whenever the build directory was configured
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS shell.qml)
    file(READ shell.qml SHELL_QML)
    string(REPLACE "settings.watchFiles: true" "settings.watchFiles: false" SHELL_QML "${SHELL_QML}")
    file(WRITE "${CMAKE_BINARY_DIR}/qml/shell.qml" "${SHELL_QML}")
    install(FILES "${CMAKE_BINARY_DIR}/qml/shell.qml" DESTINATION "${INSTALL_QSCONFDIR}")

    install(FILES LICENSE DESTINATION "${INSTALL_QSCONFDIR}")
endif()
