#!/bin/bash

. "$PROJECTPATH/.warp/bin/rabbit_help.sh"

rabbit_compose_has_service() {
    local _file="$1"
    [ -f "$_file" ] && grep -Eq '^  rabbitmq:[[:space:]]*$' "$_file"
}

rabbit_env_has_config() {
    [ -f "$ENVIRONMENTVARIABLESFILE" ] && grep -Eq '^RABBIT(MQ)?_' "$ENVIRONMENTVARIABLESFILE"
}

rabbit_compose_render_with_service() {
    local _source="$1"
    local _target="$2"
    local _template="$PROJECTPATH/.warp/setup/rabbit/tpl/rabbit.yml"

    [ -f "$_source" ] && [ -f "$_template" ] || return 1
    awk -v template="$_template" '
        /^networks:[[:space:]]*$/ && !added {
            while ((getline line < template) > 0) print line
            close(template)
            print ""
            added = 1
        }
        { print }
        END { if (!added) exit 2 }
    ' "$_source" > "$_target"
}

rabbit_add() {
    local _volume="$PROJECTPATH/.warp/docker/volumes/rabbitmq"
    local _config_dir="$PROJECTPATH/.warp/docker/config/rabbitmq"
    local _config_source="$PROJECTPATH/.warp/setup/rabbit/config/rabbitmq/rabbitmq.conf"
    local _config_target="$_config_dir/rabbitmq.conf"
    local _password=""
    local _length="${STRONG_PASSWORD_LENGTH:-32}"
    local _tmpdir=""
    local _file=""
    local _tmp=""
    local _status=0
    local _files=("$DOCKERCOMPOSEFILE" "$DOCKERCOMPOSEFILEDEV" "$DOCKERCOMPOSEFILEPROD")

    if rabbit_env_has_config || rabbit_compose_has_service "$DOCKERCOMPOSEFILE"; then
        warp_message_warn "RabbitMQ is already configured; no changes were made."
        return 0
    fi
    if [ -e "$_volume" ]; then
        warp_message_error "RabbitMQ volume already exists: $_volume"
        warp_message_error "rabbit add only supports a new service and will not migrate or reinitialize existing data."
        return 1
    fi
    [ -f "$ENVIRONMENTVARIABLESFILE" ] || { warp_message_error "file not found $(basename "$ENVIRONMENTVARIABLESFILE")"; return 1; }
    [ -f "$_config_source" ] || { warp_message_error "RabbitMQ configuration template not found: $_config_source"; return 1; }
    [ ! -e "$_config_target" ] || { warp_message_error "RabbitMQ configuration already exists: $_config_target"; return 1; }

    for _file in "${_files[@]}"; do
        [ -f "$_file" ] || { warp_message_error "compose file not found: $_file"; return 1; }
        if rabbit_compose_has_service "$_file"; then
            warp_message_warn "RabbitMQ is already configured in $_file; no changes were made."
            return 0
        fi
    done

    _tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/warp-rabbit-add.XXXXXX") || return 1
    for _file in "${_files[@]}"; do
        _tmp="$_tmpdir/$(basename "$_file")"
        rabbit_compose_render_with_service "$_file" "$_tmp"
        _status=$?
        if [ "$_status" -ne 0 ]; then
            warp_message_error "could not add RabbitMQ before the root networks block in $_file"
            rm -rf "$_tmpdir"
            return 1
        fi
    done

    _password=$(warp_env_random_dotenv_password "$_length") || { rm -rf "$_tmpdir"; return 1; }
    [ "${#_password}" -eq "$_length" ] || { warp_message_error "could not generate RabbitMQ password"; rm -rf "$_tmpdir"; return 1; }
    cp "$ENVIRONMENTVARIABLESFILE" "$_tmpdir/env.original" || { rm -rf "$_tmpdir"; return 1; }
    for _file in "${_files[@]}"; do
        cp "$_file" "$_tmpdir/$(basename "$_file").original" || { rm -rf "$_tmpdir"; return 1; }
    done
    mkdir -p "$_volume" || { warp_message_error "could not create RabbitMQ volume directory: $_volume"; rm -rf "$_tmpdir"; return 1; }
    mkdir -p "$_config_dir" || { rmdir "$_volume" 2>/dev/null || true; rm -rf "$_tmpdir"; return 1; }
    cp "$_config_source" "$_config_target" || { rmdir "$_config_dir" 2>/dev/null || true; rmdir "$_volume" 2>/dev/null || true; rm -rf "$_tmpdir"; return 1; }

    {
        echo ""
        echo "# RabbitMQ"
        echo "RABBIT_VERSION=4.3.8-management"
        echo "RABBIT_BINDED_PORT=8081"
        echo "RABBITMQ_DEFAULT_USER=mage"
        echo "RABBITMQ_DEFAULT_PASS=$_password"
        echo "RABBITMQ_DEFAULT_VHOST=/"
    } >> "$ENVIRONMENTVARIABLESFILE" || {
        rmdir "$_volume" 2>/dev/null || true
        rm -f "$_config_target"
        rmdir "$_config_dir" 2>/dev/null || true
        rm -rf "$_tmpdir"
        return 1
    }

    for _file in "${_files[@]}"; do
        mv "$_tmpdir/$(basename "$_file")" "$_file" || _status=1
        if [ "$_status" -ne 0 ]; then
            for _file in "${_files[@]}"; do
                [ -f "$_tmpdir/$(basename "$_file").original" ] && cp "$_tmpdir/$(basename "$_file").original" "$_file"
            done
            cp "$_tmpdir/env.original" "$ENVIRONMENTVARIABLESFILE"
            rmdir "$_volume" 2>/dev/null || true
            rm -f "$_config_target"
            rmdir "$_config_dir" 2>/dev/null || true
            warp_message_error "could not update compose files; originals were restored"
            rm -rf "$_tmpdir"
            return 1
        fi
    done
    rm -rf "$_tmpdir"
    warp_message "RabbitMQ configured. Run $(warp_message_info 'warp start') to create the service."
}

rabbit_require_running() {
    local _container=""
    _container=$(docker-compose -f "$DOCKERCOMPOSEFILE" ps -q rabbitmq 2>/dev/null)
    [ -n "$_container" ] || { warp_message_error "RabbitMQ is not running; run warp start first."; return 1; }
}

rabbit_info() {
    local _version=""
    local _port=""
    local _user=""
    local _password=""
    local _vhost=""
    warp_check_env_file || { warp_message_error "file not found $(basename "$ENVIRONMENTVARIABLESFILE")"; return 1; }
    _version=$(warp_env_read_var RABBIT_VERSION)
    [ -n "$_version" ] || { warp_message_warn "RabbitMQ is not configured."; return 0; }
    _port=$(warp_env_read_var RABBIT_BINDED_PORT)
    _user=$(warp_env_read_var RABBITMQ_DEFAULT_USER)
    _password=$(warp_env_read_var RABBITMQ_DEFAULT_PASS)
    _vhost=$(warp_env_read_var RABBITMQ_DEFAULT_VHOST)
    warp_message ""
    warp_message_info "* RabbitMQ"
    warp_message "Rabbit Version:             $(warp_message_info "$_version")"
    warp_message "Host:                       $(warp_message_info 'rabbitmq')"
    warp_message "RABBIT_DATA:                $(warp_message_info "$PROJECTPATH/.warp/docker/volumes/rabbitmq")"
    warp_message "Port (container):           $(warp_message_info '5672')"
    warp_message "Management UI:              $(warp_message_info "http://127.0.0.1:$_port")"
    warp_message "Access User:                $(warp_message_info "$_user")"
    warp_message "Virtual host:               $(warp_message_info "$_vhost")"
    warp_message "Access Password:            $(warp_message_info "$_password")"
    warp_message ""
}

rabbit_health() {
    rabbit_require_running || return 1
    docker-compose -f "$DOCKERCOMPOSEFILE" exec -T rabbitmq rabbitmq-diagnostics -q ping || return 1
    warp_message "RabbitMQ healthcheck $(warp_message_ok '[ok]')"
}

rabbit_diagnostics() {
    rabbit_require_running || return 1
    docker-compose -f "$DOCKERCOMPOSEFILE" exec -T rabbitmq rabbitmq-diagnostics -q ping || return 1
    docker-compose -f "$DOCKERCOMPOSEFILE" exec -T rabbitmq rabbitmq-diagnostics -q check_local_alarms || return 1
    docker-compose -f "$DOCKERCOMPOSEFILE" exec -T rabbitmq rabbitmq-diagnostics -q listeners || return 1
}

rabbitmq_simil_ssh() {
    local _user="rabbitmq"
    case "$1" in
        --root) _user="root" ;;
        ""|--rabbitmq) ;;
        -h|--help) rabbitmq_ssh_help; return 0 ;;
        *) rabbitmq_ssh_wrong_input; return 1 ;;
    esac
    rabbit_require_running || return 1
    docker-compose -f "$DOCKERCOMPOSEFILE" exec -u "$_user" rabbitmq sh
}

rabbitmq_ssh_wrong_input() { warp_message_error "Wrong input."; rabbitmq_ssh_help; }

rabbit_main() {
    case "$1" in
        add|enable) rabbit_add ;;
        info) rabbit_info ;;
        health) rabbit_health ;;
        diagnostics) rabbit_diagnostics ;;
        ssh) shift; rabbitmq_simil_ssh "$@" ;;
        -h|--help|"") rabbit_help_usage ;;
        *) rabbit_help_usage; return 1 ;;
    esac
}
