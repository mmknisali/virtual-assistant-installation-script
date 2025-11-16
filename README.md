# Voice Assistant Backend

## Installation

1. Run the provided `install.sh` script as a regular user (not as root or with `sudo`):

   ```bash
   ./install.sh
   ```

   This script will:
   - Update system packages
   - Install required system dependencies
   - Install Python packages
   - Create the service directory
   - Create the backend application
   - Create a systemd service
   - Configure the firewall
   - Enable and start the service

2. After the installation is complete, the script will provide you with the server details, including the URL and useful commands.

3. **Note:** The first request will be slow as the model downloads (~500MB). Check the logs with `sudo journalctl -u voice-assistant -f`.

4. **Important:** Run `ollama run qwen:0.5b` and restart your system before doing anything else.

## Usage

The Voice Assistant Backend provides two main endpoints:

1. `/chat`: Accepts a `POST` request with a JSON payload containing the user's text input and an optional user ID. The backend will generate a response based on the input and the conversation history.

   Example request:
   ```json
   {
     "text": "Hello",
     "user_id": "default",
     "clear_history": false
   }
   ```

   Example response:
   ```json
   {
     "response": "Hello! How can I assist you today?",
     "user_text": "Hello",
     "conversation_length": 2
   }
   ```

2. `/command`: Accepts a `POST` request with a JSON payload containing a command and optional parameters. The backend will attempt to process the command and return a response.

   Example request:
   ```json
   {
     "command": "What time is it?",
     "parameters": {}
   }
   ```

   Example response:
   ```json
   {
     "response": "The current time is 2:30 PM",
     "command_type": "time",
     "data": {
       "time": "2:30 PM"
     }
   }
   ```

## API

The Voice Assistant Backend exposes the following API endpoints:

- `GET /`: Returns the current status of the service, including the model name and device.
- `POST /chat`: Handles user chat requests and generates responses.
- `POST /command`: Processes user commands and returns the appropriate response.
- `GET /status`: Retrieves the current status of the service, including the number of active conversations and GPU availability.
- `DELETE /conversation/{user_id}`: Clears the conversation history for the specified user.

## Contributing

Contributions to the Voice Assistant Backend are welcome. If you encounter any issues or have suggestions for improvements, please feel free to open an issue or submit a pull request on the project's repository.

## License

This project is licensed under the [MIT License](LICENSE).

## Testing

The Voice Assistant Backend does not currently have a dedicated test suite. However, you can test the API endpoints using tools like `curl` or a web development framework's testing capabilities.

For example, you can use the following `curl` commands to test the API:

```bash
# Check the service status
curl http://$SERVER_IP:8000/

# Send a chat request
curl -X POST http://$SERVER_IP:8000/chat -H 'Content-Type: application/json' -d '{"text": "Hello"}'

# Send a command request
curl -X POST http://$SERVER_IP:8000/command -H 'Content-Type: application/json' -d '{"command": "What time is it?"}'
```

Replace `$SERVER_IP` with the actual IP address of your server.
