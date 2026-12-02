idf_component_register(
    SRCS "main.c" "board_io.c"
    INCLUDE_DIRS "." "../include"
    PRIV_REQUIRES esp_driver_gpio esp_driver_uart esp_driver_dac esp_adc esp_timer esp_rom
                  esp_system log freertos
)
