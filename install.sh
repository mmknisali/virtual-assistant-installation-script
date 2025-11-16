#!/bin/bash

# Voice Assistant Backend - Automated Installer
# This script sets up a 24/7 voice assistant backend service on Ubuntu

set -e  # Exit on any error

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m' # No Color

echo -e "${BLUE}======================================${NC}"
echo -e "${BLUE}Voice Assistant Backend Installer${NC}"
echo -e "${BLUE}======================================${NC}"
echo ""

# Check if running as root
if [ "$EUID" -eq 0 ]; then 
    echo -e "${RED}Error: Do not run this script as root or with sudo${NC}"
    echo -e "${YELLOW}Run it as a regular user: ./install.sh${NC}"
    exit 1
fi

# Get current username
CURRENT_USER=$(whoami)
echo -e "${GREEN}Installing for user: $CURRENT_USER${NC}"
echo ""

# Confirm
read -p "This will install system packages and create a service. Continue? (y/n) " -n 1 -r
echo
if [[ ! $REPLY =~ ^[Yy]$ ]]; then
    echo -e "${RED}Installation cancelled.${NC}"
    exit 1
fi

echo -e "${YELLOW}[1/10] Updating system packages...${NC}"
sudo apt update && sudo apt upgrade -y

echo -e "${YELLOW}[2/10] Installing system dependencies...${NC}"
sudo apt install python3-pip git -y

echo -e "${YELLOW}[3/10] Installing Python packages (this may take a while)...${NC}"
sudo pip3 install --break-system-packages fastapi uvicorn[standard]
sudo pip3 install --break-system-packages torch transformers accelerate bitsandbytes
sudo pip3 install --break-system-packages sentencepiece protobuf

echo -e "${YELLOW}[4/10] Creating service directory...${NC}"
sudo mkdir -p /opt/voice-assistant
sudo chown $CURRENT_USER:$CURRENT_USER /opt/voice-assistant

echo -e "${YELLOW}[5/10] Creating backend application...${NC}"
cat > /opt/voice-assistant/main.py << 'EOF'
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pydantic import BaseModel
import torch
from transformers import AutoModelForCausalLM, AutoTokenizer
import json
from datetime import datetime

app = FastAPI()

# Enable CORS
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)

# Model setup
MODEL_NAME = "Qwen/Qwen2.5-0.5B-Instruct"
device = "cuda" if torch.cuda.is_available() else "cpu"

print(f"Loading model {MODEL_NAME} on {device}...")
tokenizer = AutoTokenizer.from_pretrained(MODEL_NAME)
model = AutoModelForCausalLM.from_pretrained(
    MODEL_NAME,
    torch_dtype=torch.float16 if device == "cuda" else torch.float32,
    device_map="auto"
)
model.eval()
print("Model loaded successfully!")

SYSTEM_PROMPT = """You are a helpful voice assistant. Give brief, conversational responses.
Keep answers under 2-3 sentences unless asked for more detail.
Be friendly and natural."""

conversations = {}

class QueryRequest(BaseModel):
    text: str
    user_id: str = "default"
    clear_history: bool = False

class CommandRequest(BaseModel):
    command: str
    parameters: dict = {}

@app.get("/")
async def root():
    return {
        "status": "online",
        "model": MODEL_NAME,
        "device": device
    }

@app.post("/chat")
async def chat(request: QueryRequest):
    try:
        user_id = request.user_id
        
        if request.clear_history:
            conversations[user_id] = []
        
        if user_id not in conversations:
            conversations[user_id] = []
        
        conversations[user_id].append({
            "role": "user",
            "content": request.text
        })
        
        if len(conversations[user_id]) > 10:
            conversations[user_id] = conversations[user_id][-10:]
        
        messages = [
            {"role": "system", "content": SYSTEM_PROMPT},
            *conversations[user_id]
        ]
        
        text = tokenizer.apply_chat_template(
            messages,
            tokenize=False,
            add_generation_prompt=True
        )
        
        inputs = tokenizer([text], return_tensors="pt").to(device)
        
        with torch.no_grad():
            outputs = model.generate(
                **inputs,
                max_new_tokens=150,
                do_sample=True,
                temperature=0.7,
                top_p=0.9,
                pad_token_id=tokenizer.eos_token_id
            )
        
        response = tokenizer.decode(
            outputs[0][inputs['input_ids'].shape[1]:],
            skip_special_tokens=True
        ).strip()
        
        conversations[user_id].append({
            "role": "assistant",
            "content": response
        })
        
        return {
            "response": response,
            "user_text": request.text,
            "conversation_length": len(conversations[user_id])
        }
    
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.post("/command")
async def process_command(request: CommandRequest):
    try:
        command = request.command.lower()
        
        if "time" in command or "clock" in command:
            now = datetime.now()
            time_str = now.strftime("%I:%M %p")
            return {
                "response": f"The current time is {time_str}",
                "command_type": "time",
                "data": {"time": time_str}
            }
        
        elif "date" in command or "day" in command:
            now = datetime.now()
            date_str = now.strftime("%A, %B %d, %Y")
            return {
                "response": f"Today is {date_str}",
                "command_type": "date",
                "data": {"date": date_str}
            }
        
        elif any(word in command for word in ["calculate", "plus", "minus", "times", "divided"]):
            try:
                result = eval(request.parameters.get("expression", "0"))
                return {
                    "response": f"The answer is {result}",
                    "command_type": "calculation",
                    "data": {"result": result}
                }
            except:
                return {
                    "response": "I couldn't calculate that. Please try again.",
                    "command_type": "calculation",
                    "data": {"error": "Invalid expression"}
                }
        
        else:
            chat_request = QueryRequest(text=command)
            return await chat(chat_request)
    
    except Exception as e:
        raise HTTPException(status_code=500, detail=str(e))

@app.get("/status")
async def get_status():
    return {
        "status": "running",
        "model": MODEL_NAME,
        "device": device,
        "active_conversations": len(conversations),
        "gpu_available": torch.cuda.is_available()
    }

@app.delete("/conversation/{user_id}")
async def clear_conversation(user_id: str):
    if user_id in conversations:
        del conversations[user_id]
    return {"message": f"Conversation cleared for {user_id}"}

if __name__ == "__main__":
    import uvicorn
    uvicorn.run(app, host="0.0.0.0", port=8000)
EOF

echo -e "${YELLOW}[6/10] Creating log directory...${NC}"
sudo mkdir -p /var/log/voice-assistant
sudo chown $CURRENT_USER:$CURRENT_USER /var/log/voice-assistant

echo -e "${YELLOW}[7/10] Creating systemd service...${NC}"
sudo tee /etc/systemd/system/voice-assistant.service > /dev/null << EOF
[Unit]
Description=Voice Assistant Backend Service
After=network.target

[Service]
Type=simple
User=$CURRENT_USER
WorkingDirectory=/opt/voice-assistant
ExecStart=/usr/bin/python3 /opt/voice-assistant/main.py
Restart=always
RestartSec=10
StandardOutput=append:/var/log/voice-assistant/output.log
StandardError=append:/var/log/voice-assistant/error.log

Nice=-5
CPUSchedulingPolicy=other

[Install]
WantedBy=multi-user.target
EOF

echo -e "${YELLOW}[8/10] Configuring firewall...${NC}"
sudo ufw allow 8000/tcp
sudo ufw --force enable

echo -e "${YELLOW}[9/10] Enabling and starting service...${NC}"
sudo systemctl daemon-reload
sudo systemctl enable voice-assistant
sudo systemctl start voice-assistant

echo -e "${YELLOW}[10/10] Waiting for service to start...${NC}"
sleep 3

# Check if service is running
if sudo systemctl is-active --quiet voice-assistant; then
    echo -e "${GREEN}✓ Service is running!${NC}"
else
    echo -e "${RED}✗ Service failed to start. Checking logs...${NC}"
    sudo journalctl -u voice-assistant -n 20 --no-pager
    exit 1
fi

# Get server IP
SERVER_IP=$(hostname -I | awk '{print $1}')

echo ""
echo -e "${GREEN}======================================${NC}"
echo -e "${GREEN}Installation Complete!${NC}"
echo -e "${GREEN}======================================${NC}"
echo ""
echo -e "${BLUE}Server Details:${NC}"
echo -e "  Status: ${GREEN}Running${NC}"
echo -e "  URL: ${YELLOW}http://$SERVER_IP:8000${NC}"
echo -e "  Local: ${YELLOW}http://localhost:8000${NC}"
echo ""
echo -e "${BLUE}Useful Commands:${NC}"
echo -e "  Check status:  ${YELLOW}sudo systemctl status voice-assistant${NC}"
echo -e "  View logs:     ${YELLOW}sudo journalctl -u voice-assistant -f${NC}"
echo -e "  Restart:       ${YELLOW}sudo systemctl restart voice-assistant${NC}"
echo -e "  Stop:          ${YELLOW}sudo systemctl stop voice-assistant${NC}"
echo ""
echo -e "${BLUE}Testing the API:${NC}"
echo -e "  ${YELLOW}curl http://$SERVER_IP:8000/${NC}"
echo -e "  ${YELLOW}curl -X POST http://$SERVER_IP:8000/chat -H 'Content-Type: application/json' -d '{\"text\": \"Hello\"}'${NC}"
echo ""
echo -e "${YELLOW}Note: First request will be slow as the model downloads (~500MB)${NC}"
echo -e "${YELLOW}Check logs with: sudo journalctl -u voice-assistant -f${NC}"
echo ""
echo -e "${RED}NOTE: RUN ollama run qwen:0.5b and restart your system before doing anything else!!!!!!! ${NC}"
echo -e "${GREEN}Use this IP in your Android app: $SERVER_IP${NC}"
echo ""
