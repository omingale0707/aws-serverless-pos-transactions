#!/bin/bash

set -e

# Path to lambda source folder
LAMBDA_SRC="lambdas"

# Find all .py files in lambdas folder (each is a Lambda function)
for LAMBDA_FILE in ${LAMBDA_SRC}/*.py; do
    LAMBDA_NAME=$(basename "$LAMBDA_FILE" .py)
    echo "Packaging $LAMBDA_NAME..."

    # Clean up previous build
    rm -rf build_$LAMBDA_NAME
    mkdir build_$LAMBDA_NAME

    # Install dependencies from root requirements.txt
    uv pip install -r requirements.txt --target build_$LAMBDA_NAME/

    # Copy lambda source
    cp "$LAMBDA_FILE" build_$LAMBDA_NAME/

    # Create zip
    cd build_$LAMBDA_NAME
    zip -r "../${LAMBDA_NAME}.zip" .
    cd ..

    # Clean up
    rm -rf build_$LAMBDA_NAME
done

echo "All Lambda functions packaged with dependencies."