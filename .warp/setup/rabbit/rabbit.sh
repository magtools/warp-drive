#!/bin/bash +x

warp_message ""
warp_message_info "Configuring Rabbit Service"

while : ; do
    respuesta_rabbit=$( warp_question_ask_default "Do you want to add a service for Rabbit? $(warp_message_info [y/N]) " "N" )

    if [ "$respuesta_rabbit" = "Y" ] || [ "$respuesta_rabbit" = "y" ] || [ "$respuesta_rabbit" = "N" ] || [ "$respuesta_rabbit" = "n" ] ; then
        break
    else
        warp_message_warn "wrong answer, you must select between two options: $(warp_message_info [Y/n]) "
    fi
done

if [ "$respuesta_rabbit" = "Y" ] || [ "$respuesta_rabbit" = "y" ]
then

    resp_version_rabbit="4.3.8-management"
    warp_message_info2 "RabbitMQ version: $resp_version_rabbit, internal endpoint: $(warp_message_bold 'rabbitmq:5672')"

    while : ; do
        rabbit_binded_port=$( warp_question_ask_default "Mapping container port 15672 to your machine port (host): $(warp_message_info [8081]) " "8081" )

        if ! warp_net_port_in_use $rabbit_binded_port ; then
            warp_message_info2 "the selected port is: $rabbit_binded_port, the port mapping is: $(warp_message_bold '127.0.0.1:'$rabbit_binded_port' ---> container_host:15672')"
            break
        else
            warp_message_warn "The port $rabbit_binded_port is busy, choose another one\n"
        fi;
    done

    rabbit_default_user=$( warp_question_ask_default "Choose the default user: $(warp_message_info [mage]) " "mage" )
    warp_message_info2 "Selected Rabbit User: $rabbit_default_user"

    warp_compose_sample_append_dev "$PROJECTPATH/.warp/setup/rabbit/tpl/rabbit.yml" || exit 1
    mkdir -p "$PROJECTPATH/.warp/docker/config/rabbitmq" || exit 1
    cp "$PROJECTPATH/.warp/setup/rabbit/config/rabbitmq/rabbitmq.conf" "$PROJECTPATH/.warp/docker/config/rabbitmq/rabbitmq.conf" || exit 1

    echo "# RabbitMQ" >> $ENVIRONMENTVARIABLESFILESAMPLE
    echo "RABBIT_VERSION=$resp_version_rabbit" >> $ENVIRONMENTVARIABLESFILESAMPLE
    echo "RABBIT_BINDED_PORT=$rabbit_binded_port"  >> $ENVIRONMENTVARIABLESFILESAMPLE
    echo "RABBITMQ_DEFAULT_USER=$rabbit_default_user" >> $ENVIRONMENTVARIABLESFILESAMPLE
    echo "RABBITMQ_DEFAULT_PASS="  >> $ENVIRONMENTVARIABLESFILESAMPLE
    echo "RABBITMQ_DEFAULT_VHOST=/" >> $ENVIRONMENTVARIABLESFILESAMPLE

    echo "" >> $ENVIRONMENTVARIABLESFILESAMPLE

    warp_message ""
fi; 
