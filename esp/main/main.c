#include <stdio.h>
#include "esp_log.h"
#include "esp_err.h"
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "driver/i2c_master.h"

#define I2C_MASTER_SDA_IO   8       // Change to your SDA GPIO pin (e.g., GPIO 5 for ESP32-C3)
#define I2C_MASTER_SCL_IO   9       // Change to your SCL GPIO pin (e.g., GPIO 6 for ESP32-C3)
#define I2C_MASTER_PORT     I2C_NUM_0

static const char *TAG = "i2c_scanner";


// Assume 'bus_handle' has already been initialized (from the previous step)
void communicate_with_device(i2c_master_bus_handle_t bus_handle, uint8_t tx_rx_data)
{
    // 1. Configure the target I2C slave device
    i2c_device_config_t dev_config = {
        .dev_addr_length = I2C_ADDR_BIT_LEN_7,
        .device_address = 0x42,               // Your target address
        .scl_speed_hz = 100000,               // Standard 100kHz speed
    };

    i2c_master_dev_handle_t dev_handle;
    // Register the device to the bus
    ESP_ERROR_CHECK(i2c_master_bus_add_device(bus_handle, &dev_config, &dev_handle));

    // 2. Transmit (Send) 1 Byte to the device
    uint8_t tx_data = tx_rx_data; // The data byte you want to send
    esp_err_t err_write = i2c_master_transmit(dev_handle, &tx_data, 1, 100); // 100ms timeout
    
    if (err_write == ESP_OK) {
        ESP_LOGI(TAG, "Successfully sent byte: 0x%02X to 0x42", tx_data);
    } else {
        ESP_LOGE(TAG, "Failed to send data. Error: %s", esp_err_to_name(err_write));
    }

    // 3. Receive (Read) 1 Byte from the device
    uint8_t rx_data = 0;
    esp_err_t err_read = i2c_master_receive(dev_handle, &rx_data, 1, 100); // 100ms timeout

    if (err_read == ESP_OK) {
        ESP_LOGI(TAG, "Successfully read byte: 0x%02X from 0x42", rx_data);
    } else {
        ESP_LOGE(TAG, "Failed to read data. Error: %s", esp_err_to_name(err_read));
    }

    // 4. (Optional) Remove the device handle if you won't use it anymore
    // ESP_ERROR_CHECK(i2c_master_bus_rm_device(dev_handle));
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
        .flags.enable_internal_pullup = true, // Enable internal pull-ups (external preferred)
    };

    i2c_master_bus_handle_t bus_handle = NULL;
    ESP_ERROR_CHECK(i2c_new_master_bus(&bus_config, &bus_handle));
    ESP_LOGI(TAG, "I2C initialized successfully, starting scan...");

    while (1) {
        int found_devices = 0;
        printf("     0  1  2  3  4  5  6  7  8  9  a  b  c  d  e  f\n");
        
        // Scan standard 7-bit addresses from 0x08 to 0x77
        for (int i = 0; i < 128; i += 16) {
            printf("%02x: ", i);
            for (int j = 0; j < 16; j++) {
                int addr = i + j;
                if (addr < 0x08 || addr > 0x77) {
                    printf("   ");
                    continue;
                }

                // Probe the address (-1 means default timeout)
                esp_err_t ret = i2c_master_probe(bus_handle, addr, -1);
                if (ret == ESP_OK) {
                    printf("%02x ", addr);
                    found_devices++;
                } else {
                    printf("-- ");
                }
            }
            printf("\n");
        }
                
        if (found_devices == 0) {
            ESP_LOGI(TAG, "No I2C devices found.");
        } else {
            ESP_LOGI(TAG, "Found %d device(s).", found_devices);
        }

        // Communicate with the device at address 0x42
        for (size_t i = 0; i < 256; i++)
        {
            /* code */
            communicate_with_device(bus_handle, i);
            vTaskDelay(pdMS_TO_TICKS(10)); // Delay between each communication
        }
        for (size_t i = 0; i < 256; i++)
        {
            /* code */
            communicate_with_device(bus_handle, 255 - i);
            vTaskDelay(pdMS_TO_TICKS(10)); // Delay between each communication
        }        


        vTaskDelay(pdMS_TO_TICKS(2000)); // Scan every 5 seconds
    }
}
