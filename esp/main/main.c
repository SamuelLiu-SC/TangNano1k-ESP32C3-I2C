#include <stdio.h>
#include "esp_log.h"
#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "driver/i2c_master.h"

#define I2C_MASTER_SDA_IO   8       // SDA GPIO pin
#define I2C_MASTER_SCL_IO   9       // SCL GPIO pin
#define I2C_MASTER_PORT     I2C_NUM_0
#define SLAVE_ADDR          0x42    // FPGA I2C slave address
#define I2C_RETRY_MAX       3       // Max retries for failed writes

static const char *TAG = "i2c_pwm_16bit";

// Helper function to write with retry logic
esp_err_t i2c_write_with_retry(i2c_master_dev_handle_t dev_handle, uint8_t *data, size_t len)
{
    for (int attempt = 0; attempt < I2C_RETRY_MAX; attempt++) {
        esp_err_t ret = i2c_master_transmit(dev_handle, data, len, -1);
        if (ret == ESP_OK) {
            return ESP_OK;
        }
        if (attempt < I2C_RETRY_MAX - 1) {
            vTaskDelay(pdMS_TO_TICKS(1));  // 1ms delay before retry
        }
    }
    return ESP_ERR_TIMEOUT;  // Return timeout after all retries exhausted
}

void app_main(void)
{
    // 1. Configure the I2C master bus
    i2c_master_bus_config_t bus_config = {
        .clk_source = I2C_CLK_SRC_DEFAULT,
        .i2c_port = I2C_MASTER_PORT,
        .scl_io_num = I2C_MASTER_SCL_IO,
        .sda_io_num = I2C_MASTER_SDA_IO,
        .glitch_ignore_cnt = 7,
        .flags.enable_internal_pullup = true,
    };

    i2c_master_bus_handle_t bus_handle = NULL;
    ESP_ERROR_CHECK(i2c_new_master_bus(&bus_config, &bus_handle));
    ESP_LOGI(TAG, "I2C master initialized successfully");

    // 2. Configure the target I2C slave device
    i2c_device_config_t dev_cfg = {
        .dev_addr_length = I2C_ADDR_BIT_LEN_7,
        .device_address = SLAVE_ADDR,
        .scl_speed_hz = 100000,  // 100 kHz
    };

    i2c_master_dev_handle_t dev_handle = NULL;
    ESP_ERROR_CHECK(i2c_master_bus_add_device(bus_handle, &dev_cfg, &dev_handle));
    ESP_LOGI(TAG, "Device added at address 0x%02X", SLAVE_ADDR);

    uint32_t pwm_value = 0;
    uint8_t data[2];

    while (1) {
        // Ramp PWM from 0 to 65535
        for (pwm_value = 0; pwm_value <= 65535; pwm_value += 256) {
            // Split 16-bit value into two 8-bit bytes (high byte first, then low byte)
            data[0] = (pwm_value >> 8) & 0xFF;  // High byte
            data[1] = pwm_value & 0xFF;         // Low byte

            // Write 2 bytes to the FPGA slave with retry logic
            esp_err_t ret = i2c_write_with_retry(dev_handle, data, sizeof(data));
            if (ret == ESP_OK) {
                ESP_LOGI(TAG, "PWM set to 0x%04X (high=0x%02X, low=0x%02X)", pwm_value, data[0], data[1]);
            } else {
                ESP_LOGE(TAG, "Failed to write PWM value after retries: %s", esp_err_to_name(ret));
            }

            vTaskDelay(pdMS_TO_TICKS(10));  // 10 ms between updates
        }

        // Ramp back down
        for (pwm_value = 65535; pwm_value >= 256; pwm_value -= 256) {
            data[0] = (pwm_value >> 8) & 0xFF;
            data[1] = pwm_value & 0xFF;

            esp_err_t ret = i2c_write_with_retry(dev_handle, data, sizeof(data));
            if (ret == ESP_OK) {
                ESP_LOGI(TAG, "PWM set to 0x%04X", pwm_value);
            } else {
                ESP_LOGE(TAG, "Failed to write PWM value after retries: %s", esp_err_to_name(ret));
            }

            vTaskDelay(pdMS_TO_TICKS(10));
        }
    }
}
